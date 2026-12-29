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

        [switch]$ContentExplorer,

        [switch]$SkipConnectionRefresh,

        [switch]$RawResponse,

        [switch]$PreserveJsonArray,

        [switch]$PreserveJsonDateStrings,

        [switch]$ValidateJsonMemberNames,

        [switch]$RequireHttp200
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
        Uri                = $requestUri
        Method             = $Method
        WebSession         = $resolvedSession
        Headers            = if ($Headers) { $Headers } else { @{} }
        # Check returned HTTP statuses ourselves so the web cmdlet does not publish a raw HTTP error.
        # Ignore also allows the response through after a nonterminating redirect-limit error.
        ErrorAction        = 'Ignore'
        SkipHttpErrorCheck = $true
    }

    if ('x-xsrf-token' -in $invokeParams.Headers.psbase.Keys) {
        $invokeParams.MaximumRedirection = 0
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

    $response = $null
    $dispatchFailure = $null
    Assert-PurviewConnectionNotDisconnected @connectionGuard
    try {
        $dispatchUtc = [datetime]::UtcNow
        # Content Explorer carries its tenant in the query and x-tid only.
        $options = if ($ContentExplorer) { @{ ExcludeDefaultHeaders = @('tenantid', 'client-type') } } else { @{} }
        $response = Invoke-PurviewSessionWebRequest -Request $invokeParams @options
    }
    catch {
        $dispatchFailure = $_
    }

    Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
    $failedResponse = if ($dispatchFailure.Exception -is [Microsoft.PowerShell.Commands.HttpResponseException]) {
        $dispatchFailure.Exception.Response
    }
    elseif ($response -is [Microsoft.PowerShell.Commands.WebResponseObject] -and -not $response.BaseResponse.IsSuccessStatusCode) {
        $response.BaseResponse
    }
    $unexpectedHtml = -not $RawResponse -and -not $dispatchFailure -and -not $failedResponse -and
        $null -ne $response -and (Test-PurviewUnexpectedHtmlResponse -Content $response.Content)
    if ($dispatchFailure -or $failedResponse -or $null -eq $response -or $unexpectedHtml) {
        # Native transport errors can still reach PowerShell's error collections.
        # Keep the error raised by this adapter free of the original error and response.
        $message = if ($unexpectedHtml) {
            "Purview page request returned unexpected HTML for $Method."
        }
        else {
            "Purview page request failed for $Method."
        }
        $diagnostics = @{ DispatchUtc = $dispatchUtc }
        $diagnosticResponse = if ($unexpectedHtml -and $response -is [Microsoft.PowerShell.Commands.WebResponseObject]) {
            $response.BaseResponse
        }
        else {
            $failedResponse
        }
        if ($diagnosticResponse) {
            $statusCode = [int]$diagnosticResponse.StatusCode
            if ($statusCode -ge 100 -and $statusCode -le 599) {
                $diagnostics.StatusCode = $statusCode
                $message += " HTTP $statusCode."
            }

            $contentHeaders = $diagnosticResponse.Content.Headers.NonValidated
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
                if ($diagnosticResponse.Headers.NonValidated.Contains($name)) {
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

    if ($RequireHttp200 -and $response.StatusCode -ne 200) {
        throw 'Purview page request requires HTTP 200.'
    }

    if ($RawResponse) {
        return $response
    }

    $content = $response.Content
    $contentType = [string]$response.Headers['Content-Type']
    Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
    $result = $content
    if ($contentType -match 'json' -and -not [string]::IsNullOrWhiteSpace($content)) {
        try {
            if ($ValidateJsonMemberNames) { Assert-PurviewJsonDocument -Json $content }
            $dateKind = if ($PreserveJsonDateStrings) { 'String' } else { 'Default' }
            $result = $content | ConvertFrom-Json -Depth 50 -NoEnumerate:$PreserveJsonArray -DateKind $dateKind
        }
        catch {
            if ($ValidateJsonMemberNames) {
                Remove-PurviewRequestErrorRecord -Record $_
                throw 'Invalid Purview page JSON.'
            }
            $result = $content
        }
    }

    Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
    if ($PreserveJsonArray -and $result -is [array]) {
        return ,$result
    }
    return $result
}
