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

        [switch]$RawResponse
    )

    $resolvedSession = if ($WebSession) { $WebSession } else { $script:purviewPortalSession }
    if (-not $resolvedSession) {
        $ErrorActionPreference = 'Stop'
        throw 'No Purview portal session is available. Run Connect-PurviewPortal first or provide -WebSession.'
    }

    $resolvedTenantId = if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
        $TenantId
    }
    elseif ($script:purviewPortalConnection -and $script:purviewPortalConnection.PSObject.Properties['TenantId']) {
        [string]$script:purviewPortalConnection.TenantId
    }
    else {
        $null
    }

    if ([string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        throw 'No Purview tenant ID is available. Run Connect-PurviewPortal first or provide -TenantId.'
    }

    $headers = Get-PurviewPortalRequestHeader -TenantId $resolvedTenantId -RefererPath $RefererPath -ClientPage $ClientPage -WebSession $resolvedSession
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
    $requestBody = @{
        CmdletInput = $cmdletInput
    } | ConvertTo-Json -Depth 25

    $invokeParams = @{
        Uri         = $requestUri
        Method      = 'Post'
        WebSession  = $resolvedSession
        Headers     = $headers
        Body        = $requestBody
        ContentType = 'application/json'
        ErrorAction = 'Stop'
    }

    # The admin endpoint uses POST for reads as well as writes.
    $isRead = $CmdletName -like 'Get-*'
    $writeSession = $null
    if (-not $isRead) {
        # PowerShell stores transport options on the session, including retries from earlier requests.
        $writeSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
        $writeSession.Cookies = $resolvedSession.Cookies
        $writeSession.UserAgent = $resolvedSession.UserAgent
        $writeSession.Proxy = $resolvedSession.Proxy
        $writeSession.Credentials = $resolvedSession.Credentials
        $writeSession.UseDefaultCredentials = $resolvedSession.UseDefaultCredentials
        $writeSession.Certificates = $resolvedSession.Certificates
        foreach ($key in $resolvedSession.Headers.Keys) {
            $writeSession.Headers[$key] = $resolvedSession.Headers[$key]
        }
        $writeSession.MaximumRetryCount = 0
        $writeSession.MaximumRedirection = 0
        $invokeParams.WebSession = $writeSession
        $invokeParams.MaximumRedirection = 0
        $invokeParams.MaximumRetryCount = 0
        # The web cmdlet's debug stream can contain request headers and body data.
        $invokeParams.Debug = $false
        # Handle HTTP statuses here, including the response after the cmdlet's nonterminating
        # redirect-limit error. That error carries the original request as its target.
        $invokeParams.ErrorAction = 'Ignore'
        $invokeParams.SkipHttpErrorCheck = $true
    }

    $response = $null
    $failedStatusCode = $null
    try {
        $response = Invoke-WebRequest @invokeParams
        if (-not $isRead) {
            $statusCode = [int]$response.StatusCode
            if ($statusCode -lt 200 -or $statusCode -ge 300) {
                $failedStatusCode = $statusCode
                throw 'Purview admin InvokeCommand returned an unsuccessful HTTP status.'
            }
        }

        if ($RawResponse) {
            return $response
        }

        if (Test-PurviewUnexpectedHtmlResponse -Content $response.Content) {
            throw "Purview admin InvokeCommand returned HTML instead of the expected payload for $CmdletName."
        }

        $contentType = [string]$response.Headers['Content-Type']
        if ($contentType -match 'json' -and -not [string]::IsNullOrWhiteSpace($response.Content)) {
            try {
                return $response.Content | ConvertFrom-Json -Depth 50 -ErrorAction Stop
            }
            catch {
                if ($isRead) {
                    return $response.Content
                }
                throw
            }
        }

        return $response.Content
    }
    catch {
        if ($isRead) {
            if ($null -eq $response) {
                throw "Purview admin InvokeCommand request failed for $CmdletName at $requestUri. $($_.Exception.Message)"
            }
            throw
        }

        # A transport or response failure cannot establish whether Purview ran the command.
        $message = "Purview could not confirm the outcome of $CmdletName. Check the affected object or job in Purview before retrying."
        if ($headers['request-id'] -match '^\|[a-f0-9]{32}\.[a-f0-9]{32}$') {
            $message += " Client request ID $($headers['request-id'])."
        }
        # Web and JSON exceptions can retain request headers, request bodies, or response content.
        if ($_.Exception -is [Microsoft.PowerShell.Commands.HttpResponseException]) {
            $failedStatusCode = [int]$_.Exception.Response.StatusCode
        }
        if ($failedStatusCode -ge 100 -and $failedStatusCode -le 599) {
            $message += " HTTP $failedStatusCode."
        }
        $exception = [System.InvalidOperationException]::new($message)
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            $exception, 'PurviewAdminCommandOutcomeUnknown', [System.Management.Automation.ErrorCategory]::InvalidResult, $CmdletName
        )
        # Stop the public operation even when the caller suppresses ordinary errors.
        $ErrorActionPreference = 'Stop'
        throw $errorRecord
    }
    finally {
        if ($writeSession) {
            $writeSession.Dispose()
        }
    }
}
