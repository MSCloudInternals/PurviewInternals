# Only operator configuration controls sign-in.
function Connect-Operator {
    if ($env:PURVIEW_MCP_TENANT_ID -notmatch '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\z' -or
        $env:PURVIEW_MCP_OPERATOR -notmatch '^[^@\s]+@[^@\s]+\z') { throw 'invalid_configuration' }

    if ($env:PURVIEW_MCP_AUTH -ceq 'browser') {
        Connect-PurviewPortal -Browser -PrivateSession -TenantId $env:PURVIEW_MCP_TENANT_ID -ErrorAction Stop *> $null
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
        $statusCode = $exception.Response.StatusCode ?? $exception.Data['StatusCode']
        if ($exception -is [System.Net.Http.HttpRequestException]) {
            $statusCode = $exception.StatusCode ?? $statusCode
        }
        # The RegulationTemplates, DlpEdmSchema, getEDiscoveryRolesMapping, irm/tenant/status
        # and Supervision/ServiceSettings routes all report the same path-free proxy GET failure.
        if ($null -eq $statusCode -and $exception.Message -cmatch '\APurview apiproxy request failed for (?:GET|POST)\. HTTP (401|403|404)\.\z') {
            $statusCode = [int]$Matches[1]
        }
        # Exchange Admin transport includes the backend cmdlet name.
        if ($null -eq $statusCode -and $exception.Message -cmatch
            '\APurview admin InvokeCommand request failed for Get-(?:RetentionComplianceRule|UnifiedAuditLogRetentionPolicy|ComplianceSearch(?:Action)?|ComplianceCase|AutoSensitivityLabelRule|DlpKeywordDictionary|AppRetentionComplianceRule|HoldCompliancePolicy|SupervisoryReview(?:PolicyV2|Rule)|FilePlanPropertyDepartment|RetentionPolicy(?:Tag)?|JournalRule|TransportConfig|ManagementRole|TransportRule|OrganizationConfig|AcceptedDomain|RemoteDomain|DeviceTenantPolicy)\. HTTP (401|403|404)\.\z') {
            $statusCode = [int]$Matches[1]
        }
        switch ($statusCode -as [int]) {
            401 { return 'not_connected' }
            403 { return 'access_denied' }
            404 { return 'not_found' }
        }
    }
    if ($Failure.FullyQualifiedErrorId -match '^PurviewPortal(?:Disconnected|ConnectionChanged)(?:,|$)') { return 'not_connected' }
    if ($Failure.FullyQualifiedErrorId -like 'Purview*ResponseInvalid*') { return 'invalid_response' }
    return 'upstream_failed'
}
