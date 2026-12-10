function Invoke-PurviewPageRequest {
    [CmdletBinding(DefaultParameterSetName = 'Path')]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Path')]
        [string]$Path,

        [Parameter(Mandatory, ParameterSetName = 'Uri')]
        [string]$Uri,

        [ValidateSet('Get', 'Post', 'Put', 'Patch', 'Delete')]
        [string]$Method = 'Get',

        [hashtable]$Headers,

        $Body,

        [string]$ContentType,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [switch]$SkipConnectionRefresh,

        [switch]$RawResponse
    )

    $resolvedSession = if ($WebSession) { $WebSession } else { $script:purviewPortalSession }
    if (-not $resolvedSession) {
        $ErrorActionPreference = 'Stop'
        throw 'No Purview portal session is available. Run Connect-PurviewPortal first or provide -WebSession.'
    }

    $usesActiveSession = [object]::ReferenceEquals($resolvedSession, $script:purviewPortalSession)
    $connectionGuard = @{ Epoch = $script:purviewDisconnectEpoch }
    if ($usesActiveSession) {
        $connectionGuard.ConnectionRevision = $script:purviewConnectionRevision
    }

    if ($usesActiveSession -and -not $SkipConnectionRefresh -and -not $WebSession) {
        $refreshRequired = Test-PurviewConnectionRefreshRequired -WebSession $resolvedSession
        Assert-PurviewConnectionNotDisconnected @connectionGuard
        if ($refreshRequired) {
            $null = Update-PurviewConnectionSettings
        }
    }

    $requestUri = if ($PSCmdlet.ParameterSetName -eq 'Uri') {
        $Uri
    }
    else {
        $trimmedPath = $Path.Trim()
        if ($trimmedPath -match '^https?://') {
            $trimmedPath
        }
        elseif ($trimmedPath.StartsWith('/')) {
            'https://purview.microsoft.com{0}' -f $trimmedPath
        }
        else {
            'https://purview.microsoft.com/{0}' -f $trimmedPath
        }
    }

    $invokeParams = @{
        Uri         = $requestUri
        Method      = $Method
        WebSession  = $resolvedSession
        Headers     = if ($Headers) { $Headers } else { @{} }
        ErrorAction = 'Stop'
    }

    if ($PSBoundParameters.ContainsKey('Body')) {
        if ($PSBoundParameters.ContainsKey('ContentType')) {
            $invokeParams.ContentType = $ContentType
            $invokeParams.Body = $Body
        }
        elseif ($Body -is [string]) {
            $invokeParams.ContentType = 'application/json'
            $invokeParams.Body = $Body
        }
        else {
            $invokeParams.ContentType = 'application/json'
            $invokeParams.Body = $Body | ConvertTo-Json -Depth 20
        }
    }

    Assert-PurviewConnectionNotDisconnected @connectionGuard
    try {
        $dispatchUtc = [datetime]::UtcNow
        $response = Invoke-WebRequest @invokeParams
    }
    catch {
        Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch

        # The original web error can retain the URI, request, response, and body.
        $message = "Purview page request failed for $Method."
        $diagnostics = @{ DispatchUtc = $dispatchUtc }
        if ($_.Exception -is [Microsoft.PowerShell.Commands.HttpResponseException] -and
            $null -ne $_.Exception.Response) {
            $failedResponse = $_.Exception.Response
            $statusCode = [int]$failedResponse.StatusCode
            if ($statusCode -ge 100 -and $statusCode -le 599) {
                $diagnostics.StatusCode = $statusCode
                $message += " HTTP $statusCode."
            }

            $contentHeaders = $failedResponse.Content.Headers.NonValidated
            $contentTypes = [System.Net.Http.Headers.HeaderStringValues]::new()
            if ($contentHeaders.TryGetValues('Content-Type', [ref]$contentTypes)) {
                $diagnostics.ResponseMediaType = 'other'
                $parsedType = $null
                if ($contentTypes.Count -eq 1 -and
                    [System.Net.Http.Headers.MediaTypeHeaderValue]::TryParse($contentTypes.ToString(), [ref]$parsedType)) {
                    $mediaType = $parsedType.MediaType.ToLowerInvariant()
                    if ($mediaType -in 'application/json', 'application/problem+json', 'text/html', 'text/plain') {
                        $diagnostics.ResponseMediaType = $mediaType
                    }
                }
            }

            $correlationHeaderNames = 'request-id', 'x-ms-request-id', 'x-ms-correlation-id', 'x-ms-correlation-request-id'
            $diagnostics.ResponseCorrelationHeaderNames = [string[]]@(foreach ($name in $correlationHeaderNames) {
                if ($failedResponse.Headers.NonValidated.Contains($name)) {
                    $name
                }
            })
        }

        $exception = [System.InvalidOperationException]::new($message)
        foreach ($name in $diagnostics.Keys) {
            $exception.Data[$name] = $diagnostics[$name]
        }
        $ErrorActionPreference = 'Stop'
        throw [System.Management.Automation.ErrorRecord]::new(
            $exception, 'PurviewPageRequestFailed', 'InvalidOperation', $null
        )
    }

    Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
    if ($RawResponse) {
        return $response
    }

    $content = $response.Content
    $contentType = [string]$response.Headers['Content-Type']
    Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
    if (Test-PurviewUnexpectedHtmlResponse -Content $content) {
        throw "Purview page request returned HTML instead of the expected payload for $Method $requestUri."
    }

    $result = $content
    if ($contentType -match 'json' -and -not [string]::IsNullOrWhiteSpace($content)) {
        try {
            $result = $content | ConvertFrom-Json -Depth 50
        }
        catch {
            $result = $content
        }
    }

    Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
    return $result
}
