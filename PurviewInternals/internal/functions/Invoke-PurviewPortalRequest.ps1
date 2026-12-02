function Invoke-PurviewPortalRequest {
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

        [hashtable]$ValidationHeaders,

        [hashtable]$ConnectionGuard,

        [switch]$SkipConnectionRefresh,

        [switch]$RawResponse,

        [ValidateRange(1, [int]::MaxValue)]
        [int]$ConnectionTimeoutSeconds,

        [ValidateRange(1, [int]::MaxValue)]
        [int]$OperationTimeoutSeconds
    )

    $resolvedSession = if ($WebSession) { $WebSession } else { $script:purviewPortalSession }
    if (-not $resolvedSession) {
        $ErrorActionPreference = 'Stop'
        throw 'No Purview portal session is available. Run Connect-PurviewPortal first or provide -WebSession.'
    }

    $usesActiveSession = [object]::ReferenceEquals($resolvedSession, $script:purviewPortalSession)
    if (-not $ConnectionGuard) {
        $ConnectionGuard = @{ Epoch = $script:purviewDisconnectEpoch }
        if ($usesActiveSession) {
            $ConnectionGuard.ConnectionRevision = $script:purviewConnectionRevision
        }
    }
    Assert-PurviewConnectionNotDisconnected @connectionGuard

    if ($usesActiveSession -and -not $SkipConnectionRefresh) {
        $refreshRequired = Test-PurviewConnectionRefreshRequired -WebSession $resolvedSession
        Assert-PurviewConnectionNotDisconnected @connectionGuard
        if ($refreshRequired) {
            $null = Update-PurviewConnectionSettings
        }
    }

    $requestUri = if ($PSCmdlet.ParameterSetName -eq 'Uri') {
        $Uri
    }
    elseif ($Path.StartsWith('/')) {
        'https://purview.microsoft.com{0}' -f $Path
    }
    else {
        'https://purview.microsoft.com/{0}' -f $Path
    }

    if ($ValidationHeaders) {
        # An omitted candidate tenant must not inherit the active connection's selector.
        $mergedHeaders = Get-PurviewPortalContextHeaders -Mode Portal -ClientVersion $ValidationHeaders['client-version']
        $mergedHeaders.Remove('tenantid')
        $mergedHeaders.Remove('x-tid')
        $headerOverrides = $ValidationHeaders
    }
    else {
        $mergedHeaders = Get-PurviewPortalContextHeaders -Mode Portal
        $headerOverrides = $script:purviewPortalHeaders
    }
    foreach ($override in @($headerOverrides, $Headers)) {
        if ($override) {
            foreach ($entry in $override.GetEnumerator()) {
                $mergedHeaders[$entry.Key] = $entry.Value
            }
        }
    }

    if (-not $mergedHeaders.ContainsKey('request-id')) {
        $mergedHeaders['request-id'] = '|{0}.{1}' -f ([guid]::NewGuid().ToString('N')), ([guid]::NewGuid().ToString('N'))
    }

    if (-not $mergedHeaders.ContainsKey('x-clientpkgversion') -and $script:purviewPortalConnection -and $script:purviewPortalConnection.PSObject.Properties['ClientPackageVersion']) {
        $mergedHeaders['x-clientpkgversion'] = [string]$script:purviewPortalConnection.ClientPackageVersion
    }

    if (-not $mergedHeaders.ContainsKey('x-xsrf-token')) {
        $xsrfCookie = Find-PurviewSessionCookie -WebSession $resolvedSession -Name 'XSRF-TOKEN' -EnsurePurviewHost
        if ($xsrfCookie -and -not [string]::IsNullOrWhiteSpace([string]$xsrfCookie.Value)) {
            $mergedHeaders['x-xsrf-token'] = [uri]::UnescapeDataString([string]$xsrfCookie.Value)
        }
    }

    $invokeParams = @{
        Uri         = $requestUri
        Method      = $Method
        WebSession  = $resolvedSession
        Headers     = $mergedHeaders
        ErrorAction = 'Stop'
    }

    if ($PSBoundParameters.ContainsKey('ConnectionTimeoutSeconds')) {
        $invokeParams.ConnectionTimeoutSeconds = $ConnectionTimeoutSeconds
    }
    if ($PSBoundParameters.ContainsKey('OperationTimeoutSeconds')) {
        $invokeParams.OperationTimeoutSeconds = $OperationTimeoutSeconds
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
        $response = Invoke-WebRequest @invokeParams
    }
    catch {
        Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
        throw "Purview portal request failed for $Method $requestUri. $($_.Exception.Message)"
    }

    Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
    if ($RawResponse -and -not $ValidationHeaders) {
        return $response
    }

    $content = $response.Content
    $contentType = [string]$response.Headers['Content-Type']
    Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
    if ((Test-PurviewUnexpectedHtmlResponse -Content $content) -or
        ($ValidationHeaders -and $contentType -match '^\s*text/html(?:\s*;|\s*$)')) {
        throw "Purview portal request returned HTML instead of the expected payload for $Method $requestUri."
    }

    if ($RawResponse) {
        return $response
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
