function Invoke-PurviewAdminApiCommand {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [string]$CmdletName,

        [Parameter(Mandatory)]
        [string]$RefererPath,

        [Parameter(Mandatory)]
        [string]$ClientPage,

        [string]$TenantId,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [hashtable]$Parameters,

        [hashtable]$AdditionalHeaders,

        [switch]$UseExchangeAdmin,

        [switch]$RawResponse,

        [switch]$PreserveJsonArray,

        [switch]$PreserveJsonDateStrings,

        [switch]$RequireHttp200
    )

    $connectionGuard = @{ Epoch = $script:purviewDisconnectEpoch }
    $resolvedSession = if ($WebSession) { $WebSession } else { $script:purviewPortalSession }
    if (-not $resolvedSession) {
        $ErrorActionPreference = 'Stop'
        throw 'No Purview portal session is available. Run Connect-PurviewPortal first or provide -WebSession.'
    }
    if ([object]::ReferenceEquals($resolvedSession, $script:purviewPortalSession)) {
        $connectionGuard.ConnectionRevision = $script:purviewConnectionRevision
    }

    $resolvedTenantId = Resolve-PurviewSessionTenantId -WebSession $resolvedSession -TenantId $TenantId

    if ([string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        throw 'No Purview tenant ID is available. Run Connect-PurviewPortal first or provide -TenantId.'
    }

    $headers = Get-PurviewPortalRequestHeader -TenantId $resolvedTenantId -RefererPath $RefererPath -ClientPage $ClientPage -WebSession $resolvedSession
    if ($CmdletName -eq 'Set-PolicyConfig') {
        $headers['Origin'] = 'https://purview.microsoft.com'
    }
    if ($AdditionalHeaders) {
        foreach ($entry in @($AdditionalHeaders.GetEnumerator())) {
            $headers[$entry.Key] = $entry.Value
        }
    }

    $cmdletInput = @{
        CmdletName = $CmdletName
    }

    if ($PSBoundParameters.ContainsKey('Parameters')) {
        $cmdletInput.Parameters = $Parameters
    }

    $requestUri = 'https://purview.microsoft.com/apiproxy/admin/Beta/{0}/InvokeCommand' -f $resolvedTenantId
    $requestBody = ConvertTo-PurviewRequestJson -InputObject @{ CmdletInput = $cmdletInput } -Depth 25 -Description 'Admin API request'

    # Admin commands send authenticated POSTs for both reads and writes.
    $isRead = $CmdletName -like 'Get-*'
    $requestSession = Copy-PurviewSessionForSingleAttempt -WebSession $resolvedSession
    $invokeParams = @{
        Uri                   = $requestUri
        Method                = 'Post'
        WebSession            = $requestSession
        Headers               = $headers
        Body                  = $requestBody
        ContentType           = 'application/json'
        MaximumRedirection    = 0
        MaximumRetryCount     = 0
        Debug                 = $false
        SkipHttpErrorCheck    = $true
        ErrorAction           = 'Ignore'
    }

    $response = $null
    $failedStatusCode = $null
    $noResponse = $false
    $dispatchStarted = $false
    try {
        Assert-PurviewConnectionNotDisconnected @connectionGuard
        $dispatchStarted = $true
        # Admin uses the tenant in the URL and defaults x-tid to that tenant.
        # A session's tenantid default can point at a different tenant.
        $excludedDefaults = if ($UseExchangeAdmin) { @('tenantid', 'x-servicetype') } else { @('tenantid') }
        $response = Invoke-PurviewSessionWebRequest -Request $invokeParams -ExcludeDefaultHeaders $excludedDefaults
        $noResponse = $null -eq $response
        $statusCode = $response.StatusCode
        if ($null -eq $response -or ($RequireHttp200 -and $statusCode -ne 200) -or
            ($null -eq $statusCode -and -not $isRead) -or
            ($null -ne $statusCode -and ($statusCode -lt 200 -or $statusCode -ge 300))) {
            $failedStatusCode = $statusCode
            throw 'Purview admin InvokeCommand returned an unsuccessful HTTP status.'
        }

        Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
        $content = $response.Content
        $contentType = [string]$response.Headers['Content-Type']
        Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
        if (-not $RawResponse -and (Test-PurviewUnexpectedHtmlResponse -Content $content)) {
            throw "Purview admin InvokeCommand returned HTML instead of the expected payload for $CmdletName."
        }

        $result = $content
        if (-not [string]::IsNullOrWhiteSpace($content) -and ($contentType -match 'json' -or $content -match '^\s*[\[{]')) {
            $options = [System.Text.Json.JsonDocumentOptions]@{ MaxDepth = 50; AllowDuplicateProperties = $false }
            $document = [System.Text.Json.JsonDocument]::Parse([string]$content, $options)
            try {
                Assert-PurviewJsonMemberName -Element $document.RootElement
            }
            finally {
                $document.Dispose()
            }
            $dateKind = if ($PreserveJsonDateStrings) { 'String' } else { 'Default' }
            $result = ConvertFrom-Json -InputObject $content -Depth 50 -NoEnumerate:$PreserveJsonArray -DateKind $dateKind -ErrorAction Stop
            if ($CmdletName -in 'Get-ComplianceSearch', 'Get-ComplianceCase', 'Get-ComplianceSearchAction') {
                Restore-PurviewJsonName -Record $result -Json $content -Depth 50
            }
        }

        Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
        if ($RawResponse) {
            return $response
        }
    }
    catch {
        if ($_.Exception -is [Microsoft.PowerShell.Commands.HttpResponseException]) {
            $failedStatusCode = [int]$_.Exception.Response.StatusCode
        }
        Remove-PurviewRequestErrorRecord -Record $_
        if (-not $dispatchStarted -or $isRead -or $_.FullyQualifiedErrorId -like 'PurviewPortalDisconnected*' -or
            $_.FullyQualifiedErrorId -like 'PurviewPortalConnectionChanged*') {
            Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch:$dispatchStarted
        }
        if ($isRead) {
            $message = "Purview admin InvokeCommand request failed for $CmdletName."
            if ($failedStatusCode -ge 100 -and $failedStatusCode -le 599) {
                $message += " HTTP $failedStatusCode."
            }
            $exception = [System.InvalidOperationException]::new($message)
            if ($failedStatusCode -ge 100 -and $failedStatusCode -le 599) {
                $exception.Data['StatusCode'] = [int]$failedStatusCode
            }
            $transportError = $_.Exception
            if ($failedStatusCode -in 408, 429, 500, 502, 503, 504 -or $noResponse -or
                $transportError -is [TimeoutException] -or $transportError -is [System.Threading.Tasks.TaskCanceledException] -or
                ($transportError -is [System.Net.Http.HttpRequestException] -and
                    $transportError.HttpRequestError -in 'ConnectionError', 'ResponseEnded')) {
                throw [System.Management.Automation.ErrorRecord]::new(
                    $exception,
                    'PurviewAdminReadTransient', [System.Management.Automation.ErrorCategory]::ResourceUnavailable, $CmdletName
                )
            }
            throw $exception
        }

        # A transport or response failure cannot establish whether Purview ran the command.
        $message = "Purview could not confirm the outcome of $CmdletName. Check the affected object or job in Purview before retrying."
        if ($headers['request-id'] -match '^\|[a-f0-9]{32}\.[a-f0-9]{32}$') {
            $message += " Client request ID $($headers['request-id'])."
        }
        if ($failedStatusCode -ge 100 -and $failedStatusCode -le 599) {
            $message += " HTTP $failedStatusCode."
        }
        $exception = [System.InvalidOperationException]::new($message)
        if ($failedStatusCode -ge 100 -and $failedStatusCode -le 599) {
            $exception.Data['StatusCode'] = [int]$failedStatusCode
        }
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            $exception, 'PurviewAdminCommandOutcomeUnknown', [System.Management.Automation.ErrorCategory]::InvalidResult, $CmdletName
        )
        # Stop the public operation even when the caller suppresses ordinary errors.
        $ErrorActionPreference = 'Stop'
        throw $errorRecord
    }
    finally {
        $requestSession.Dispose()
    }

    $reportsRejection = $CmdletName -in 'Set-PolicyConfig', 'New-JitConfiguration', 'Set-JitConfiguration', 'Remove-JitConfiguration'
    if ($reportsRejection -and $result.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject] -and (
            ($result.ResultStatus -is [string] -and $result.ResultStatus -in 'Failed', 'Failure', 'Error') -or
            ($result.ErrorMessage -is [string] -and -not [string]::IsNullOrWhiteSpace($result.ErrorMessage)) -or
            ($result.ErrorData -is [string] -and -not [string]::IsNullOrWhiteSpace($result.ErrorData)) -or
            ($result.ErrorData.ErrorMessage -is [string] -and -not [string]::IsNullOrWhiteSpace($result.ErrorData.ErrorMessage)) -or
            ($result.error.code -is [string] -and -not [string]::IsNullOrWhiteSpace($result.error.code)) -or
            ($result.error.message -is [string] -and -not [string]::IsNullOrWhiteSpace($result.error.message))
        )) {
        $errorId = if ($CmdletName -eq 'Set-PolicyConfig') { 'PurviewPolicyConfigWriteRejected' } else { 'PurviewAdminCommandRejected' }
        $exception = [System.InvalidOperationException]::new("Purview reported that $CmdletName failed.")
        $ErrorActionPreference = 'Stop'
        throw [System.Management.Automation.ErrorRecord]::new(
            $exception, $errorId, [System.Management.Automation.ErrorCategory]::InvalidResult, $null
        )
    }

    if ($PreserveJsonArray -and $result -is [array]) {
        return ,$result
    }
    return $result
}
