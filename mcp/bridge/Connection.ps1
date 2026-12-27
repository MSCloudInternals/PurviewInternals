# Only operator configuration controls sign-in.
function Connect-Operator {
    if ($env:PURVIEW_MCP_TENANT_ID -notmatch '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\z' -or
        $env:PURVIEW_MCP_OPERATOR -notmatch '^[^@\s]+@[^@\s]+\z') { throw 'invalid_configuration' }

    if ($env:PURVIEW_MCP_AUTH -ceq 'browser') {
        Connect-PurviewPortal -Browser -PrivateSession -TenantId $env:PURVIEW_MCP_TENANT_ID -ErrorAction Stop *> $null
    } elseif ($env:PURVIEW_MCP_AUTH -ceq 'sso') {
        Connect-PurviewPortal -SSO -TenantId $env:PURVIEW_MCP_TENANT_ID -ErrorAction Stop *> $null
    } else {
        $keyFile = $env:PURVIEW_MCP_PASSKEY_FILE
        if ([string]::IsNullOrEmpty($keyFile) -or -not [IO.Path]::IsPathFullyQualified($keyFile) -or
            -not (Test-Path -LiteralPath $keyFile -PathType Leaf)) { throw 'invalid_configuration' }
        if (-not $IsWindows -and ([int][IO.File]::GetUnixFileMode($keyFile) -band 63) -ne 0) {
            throw 'invalid_configuration'
        }
        Connect-PurviewPortal -KeyFilePath $keyFile -TenantId $env:PURVIEW_MCP_TENANT_ID -ErrorAction Stop *> $null
    }
}

function Test-VerifiedStatus {
    param($Status)
    return $Status.Connected -is [bool] -and $Status.Connected -and
        $Status.AccountVerification -ceq 'Verified' -and $Status.ResourceTenantVerification -ceq 'Verified'
}

function Assert-Operator {
    param([switch]$AfterRead, [switch]$Initial)

    try {
        if (-not $AfterRead) {
            & $module {
                if (Test-PurviewConnectionRefreshRequired -RequireXsrfCookie) {
                    Update-PurviewConnectionSettings -ErrorAction Stop > $null
                }
            }
        }
        $fresh = & $module { -not (Test-PurviewConnectionRefreshRequired -RequireXsrfCookie) }
        if ($fresh -isnot [bool] -or -not $fresh) { throw 'not_connected' }

        # Status expires on a new connection, refresh, tenant or sign-in cookie.
        $status = Get-PurviewConnection -Status -ErrorAction Stop
        if (-not $AfterRead -and $status.Connected -eq $true -and
            ($Initial -or $status.AccountVerification -ceq 'Unknown' -or $status.ResourceTenantVerification -ceq 'Unknown')) {
            $status = Get-PurviewConnection -VerifyIdentity -ErrorAction Stop
        }
        if (-not (Test-VerifiedStatus $status)) { throw 'not_connected' }

        $connection = Get-PurviewConnection -ErrorAction Stop
        if ($connection.TenantId -isnot [string] -or $connection.TenantId -ine $env:PURVIEW_MCP_TENANT_ID -or
            $connection.Username -isnot [string] -or $connection.Username -ine $env:PURVIEW_MCP_OPERATOR) {
            throw 'not_connected'
        }
    } catch {
        if ((Get-UpstreamErrorCode $_) -ceq 'access_denied') { throw 'access_denied' }
        throw 'not_connected'
    }
}

function Get-UpstreamErrorCode {
    param($Failure)

    for ($exception = $Failure.Exception; $null -ne $exception; $exception = $exception.InnerException) {
        $statusCode = $exception.Data['StatusCode'] -as [int]
        if ($statusCode -notin @(401, 403, 404)) {
            $statusCode = $exception.Response.StatusCode
            if ($exception -is [System.Net.Http.HttpRequestException]) {
                $statusCode = $exception.StatusCode ?? $statusCode
            }
        }
        # Audit config uses the portal transport. Match only complete, path-free transport errors.
        if ($null -eq $statusCode -and $exception.Message -cmatch '\APurview (?:apiproxy|portal) request failed for (?:GET|POST)\. HTTP (401|403|404)\.\z') {
            $statusCode = [int]$Matches[1]
        }
        # Exchange Admin transport includes the backend cmdlet name.
        if ($null -eq $statusCode -and $exception.Message -cmatch
            '\APurview admin InvokeCommand request failed for Get-[\w-]+\. HTTP (401|403|404)\.\z') {
            $statusCode = [int]$Matches[1]
        }
        switch ($statusCode -as [int]) {
            401 { return 'not_connected' }
            403 { return 'access_denied' }
            404 { return 'not_found' }
        }
    }
    if ($Failure.FullyQualifiedErrorId -match '^PurviewPortal(?:Disconnected|ConnectionChanged)(?:,|$)') { return 'not_connected' }
    if ($Failure.FullyQualifiedErrorId -like 'Purview*ResponseInvalid*' -or
        $Failure.FullyQualifiedErrorId -ceq 'invalid_response') { return 'invalid_response' }
    if ($Failure.ScriptStackTrace -like 'at Invoke-PurviewProxyRequest,*' -and
        $Failure.Exception.Message -ceq 'Purview apiproxy returned an invalid JSON response.') { return 'invalid_response' }
    if ($Failure.ScriptStackTrace -match '^at (?:Resolve-PurviewGraphNextLink|Assert-PurviewCollectionEnvelope|Assert-PurviewObjectCollection),' -and
        $Failure.ScriptStackTrace -match 'at Get-Purview(?:AdministrativeUnit|SubscribedSku|DirectoryRole|ServiceAnnouncementMessage|ConditionalAccessPolicy|McasAppConnector|InsiderRiskActivityAggregate|InsiderRiskAgentRiskAggregate),') {
        return 'invalid_response'
    }
    if ($Failure.ScriptStackTrace -like '*at Get-PurviewAdminAuditLogConfig,*' -and
        $Failure.ScriptStackTrace -like '*at Invoke-PurviewPortalRequest,*' -and
        ($Failure.Exception.Message -cin @('Expected a JSON object.', 'Expected a successful JSON response.', 'Ambiguous JSON property names.') -or
            $Failure.Exception.InnerException -is [System.Text.Json.JsonException])) { return 'invalid_response' }
    if ($Failure.FullyQualifiedErrorId -match '^PurviewDeviceHealthInvalidCount(,|$)') { return 'invalid_response' }
    if ($Failure.ScriptStackTrace -match 'at Get-Purview(?:TransportJournalingConfig|EDiscoveryCaseAdmin),' -and
        ($Failure.Exception.InnerException -is [System.Text.Json.JsonException] -or
            $Failure.Exception.Message -ceq 'Ambiguous JSON property names.' -or
            $Failure.ScriptStackTrace -match '^at (?:Assert-PurviewSingletonConfig|Assert-PurviewCaseAdminPrincipal),' -or
            $Failure.Exception.Message -ceq 'Ambiguous configuration response.' -or
            $Failure.Exception.Message -cmatch '^Purview reported that Get-(?:TransportConfig|eDiscoveryCaseAdmin) failed\.$')) {
        return 'invalid_response'
    }
    if ($Failure.ScriptStackTrace -match 'at Get-PurviewFilePlanProperty(Authority|Category|Citation|ReferenceId|SubCategory),' -and
        ($Failure.Exception.InnerException -is [System.Text.Json.JsonException] -or
            $Failure.Exception.Message -ceq 'Ambiguous JSON property names.' -or
            $Failure.Exception.Message -cmatch '^Purview reported that Get-FilePlanProperty(Authority|Category|Citation|ReferenceId|SubCategory) failed\.$')) {
        return 'invalid_response'
    }
    # These getters reject malformed wire data before the bridge can inspect Raw.
    if ($Failure.ScriptStackTrace -like '*at Get-PurviewInformationBarrierAnalyticsSetting,*' -and
        $Failure.Exception.Message -ceq 'Failed to parse a Purview JSON value.') { return 'invalid_response' }
    if ($Failure.ScriptStackTrace -like '*at Get-PurviewInsiderRiskSetting,*') {
        if ($Failure.FullyQualifiedErrorId -match '^(NullArray|ParameterArgumentValidationErrorNullNotAllowed|InvalidCastFromStringToInteger)(,|$)') {
            return 'invalid_response'
        }
        # Restrict generic runtime errors to the indicator getter's integer casts.
        if ($Failure.ScriptStackTrace -like 'at Get-PurviewInsiderRiskIndicatorLimit,*' -and
            $Failure.FullyQualifiedErrorId -match '^(CannotConvertArgumentNoMessage|OverflowException|RuntimeException|ConvertToFinalInvalidCastException|InvalidCastIConvertible)(,|$)') {
            return 'invalid_response'
        }
    }
    if ($Failure.ScriptStackTrace -like '*at Get-PurviewDlpSetting,*' -and
        ($Failure.FullyQualifiedErrorId -match '^(ParameterArgumentValidationErrorNullNotAllowed|InvalidCastFromStringToInteger)(,|$)' -or
            $Failure.Exception.Message -ceq 'Failed to parse a Purview JSON value.')) {
        return 'invalid_response'
    }
    if ($Failure.FullyQualifiedErrorId -match '^PurviewDlpAlertInsightUnavailable(,|$)' -or
        $Failure.FullyQualifiedErrorId -eq 'NullArray,Get-PurviewDataConnectorStatus' -or
        ($Failure.FullyQualifiedErrorId -like 'ParameterArgumentValidationErrorNullNotAllowed,*' -and
            $Failure.ScriptStackTrace -like '*at Get-PurviewDataConnectorStatus,*') -or
        ($Failure.FullyQualifiedErrorId -like 'NonNumericInputObject,*' -and
            $Failure.ScriptStackTrace -like 'at Get-PurviewDlpAlertInsight,*') -or
        $Failure.Exception.Message -cmatch '^Purview PolicyConfig (?:did not include|returned (?:a malformed|an unrecognized)) ' -or
        $Failure.ScriptStackTrace -match '^at (?:Resolve-PurviewRecordCollection|Resolve-PurviewCompliancePipelineIdentity|Assert-PurviewComplianceRecordDisplayField|Get-PurviewComplianceAssignedRuleIdentifier|ConvertFrom-PurviewComplianceEnvelopeJson),') {
        return 'invalid_response'
    }
    return 'upstream_failed'
}
