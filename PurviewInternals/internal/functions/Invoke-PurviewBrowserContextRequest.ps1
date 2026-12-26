function Invoke-PurviewBrowserContextRequest {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]$Uri,

        [ValidateSet('Get', 'Post', 'Put', 'Patch', 'Delete')]
        [string]$Method = 'Get',

        [string]$StartUrl = 'https://purview.microsoft.com/',

        [hashtable]$Headers = @{},

        [string]$Body,

        [string]$BrowserPath,

        [string]$ProfilePath,

        [string]$UserAgent,

        [ValidateRange(10, 300)]
        [int]$TimeoutSeconds = 120
    )

    $connectionGuard = @{ Epoch = $script:purviewDisconnectEpoch }
    if ([string]::IsNullOrWhiteSpace($ProfilePath)) {
        $retainedProfile = $script:purviewRetainedBrowserProfile
        if ($retainedProfile -and $script:purviewPortalSession -and
            [object]::ReferenceEquals($retainedProfile.Connection, $script:purviewPortalConnection) -and
            [object]::ReferenceEquals($retainedProfile.WebSession, $script:purviewPortalSession) -and
            (-not $BrowserPath -or [string]::Equals($BrowserPath, $retainedProfile.BrowserPath, [StringComparison]::Ordinal))) {
            $ProfilePath = $retainedProfile.ProfilePath
            $BrowserPath = $retainedProfile.BrowserPath
            $connectionGuard.ConnectionRevision = $script:purviewConnectionRevision
        }
    }

    $usesConnectionProfile = $connectionGuard.ContainsKey('ConnectionRevision')
    if ([string]::IsNullOrWhiteSpace($ProfilePath) -or -not (Test-Path -LiteralPath $ProfilePath -PathType Container) -or
        ($usesConnectionProfile -and -not (Test-Path -LiteralPath $BrowserPath -PathType Leaf))) {
        $ErrorActionPreference = 'Stop'
        throw [System.Management.Automation.ErrorRecord]::new(
            [InvalidOperationException]::new('A retained Purview browser profile is unavailable. Reconnect with Connect-PurviewPortal using a dedicated absolute -ProfilePath and omit -PrivateSession.'),
            'PurviewBrowserProfileUnavailable', 'ResourceUnavailable', $null
        )
    }

    Assert-PurviewConnectionNotDisconnected @connectionGuard
    $resolvedBrowserPath = if ($usesConnectionProfile) { $BrowserPath } else { Resolve-PurviewBrowserPath -BrowserPath $BrowserPath }
    if (-not $usesConnectionProfile) {
        # Check the marker in exactly the directory passed to the native launcher.
        $ProfilePath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ProfilePath)
    }
    $debugPort = Get-PurviewUnusedTcpPort
    $arguments = Get-PurviewBrowserLaunchArgumentList -UsePrivateSession:$false -DebugPort $debugPort -ProfileDirectory $ProfilePath -StartUrl $StartUrl -UserAgent $UserAgent
    $profileLease = $null
    $browserProcess = $null
    $browserWebSocketUrl = $null

    try {
        Assert-PurviewConnectionNotDisconnected @connectionGuard
        $requireMarker = $usesConnectionProfile -and $retainedProfile.SsoManaged
        try {
            $profileLease = Open-PurviewSsoProfile -Path $ProfilePath -ExistingOnly -RequireMarker:$requireMarker -ErrorAction Stop
        }
        catch {
            $ErrorActionPreference = 'Stop'
            throw 'The dedicated SSO profile is unavailable or busy. Close any browser using it and reconnect.'
        }
        Assert-PurviewConnectionNotDisconnected @connectionGuard
        $browserProcess = Start-PurviewBrowserProcess -BrowserPath $resolvedBrowserPath -ArgumentList $arguments
        Assert-PurviewConnectionNotDisconnected @connectionGuard
        $versionInfo = Get-PurviewBrowserCdpVersion -Port $debugPort -TimeoutSeconds 20
        $browserWebSocketUrl = [string]$versionInfo.webSocketDebuggerUrl
        $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
        $pageWebSocketUrl = $null

        do {
            Start-Sleep -Seconds 2
            Assert-PurviewConnectionNotDisconnected @connectionGuard
            $targetContext = Get-PurviewBrowserPreferredTargetContext -Port $debugPort -FallbackWebSocketUrl $browserWebSocketUrl
            if (
                $targetContext -and
                [string]$targetContext.Type -eq 'page' -and
                -not [string]::IsNullOrWhiteSpace([string]$targetContext.Url) -and
                -not [string]::IsNullOrWhiteSpace([string]$targetContext.WebSocketUrl)
            ) {
                $pageWebSocketUrl = [string]$targetContext.WebSocketUrl
                if ([string]$targetContext.Url -like 'https://purview.microsoft.com/*') {
                    break
                }
            }
        } while ((Get-Date) -lt $deadline)

        if ([string]::IsNullOrWhiteSpace($pageWebSocketUrl)) {
            throw "Unable to acquire a Purview page target for browser request execution within $TimeoutSeconds seconds."
        }

        $encodedUri = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($Uri))
        $encodedMethod = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($Method.ToUpperInvariant()))
        $encodedHeaders = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes(((@{} + $Headers) | ConvertTo-Json -Depth 20 -Compress)))
        $encodedBody = if ($PSBoundParameters.ContainsKey('Body') -and $null -ne $Body) {
            [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($Body))
        }
        else {
            ''
        }

        $expression = @"
(async () => {
  const url = new TextDecoder().decode(Uint8Array.from(atob('$encodedUri'), c => c.charCodeAt(0)));
  const method = new TextDecoder().decode(Uint8Array.from(atob('$encodedMethod'), c => c.charCodeAt(0)));
  const headers = JSON.parse(new TextDecoder().decode(Uint8Array.from(atob('$encodedHeaders'), c => c.charCodeAt(0))));
  const body = '$encodedBody' ? new TextDecoder().decode(Uint8Array.from(atob('$encodedBody'), c => c.charCodeAt(0))) : undefined;
  const response = await fetch(url, {
    method,
    headers,
    body,
    credentials: 'include'
  });
  const text = await response.text();
  return JSON.stringify({
    statusCode: response.status,
    ok: response.ok,
    contentType: response.headers.get('content-type') || '',
    body: text
  });
})()
"@

        Assert-PurviewConnectionNotDisconnected @connectionGuard
        $evaluation = Invoke-PurviewBrowserDevToolsCommand -WebSocketUrl $pageWebSocketUrl -Method 'Runtime.evaluate' -ConnectionGuard $connectionGuard -Params @{
            expression    = $expression
            awaitPromise  = $true
            returnByValue = $true
        }

        Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
        if ($evaluation.exceptionDetails) {
            throw "Browser request execution failed: $($evaluation.exceptionDetails.text)"
        }

        if (-not $evaluation.result -or [string]::IsNullOrWhiteSpace([string]$evaluation.result.value)) {
            throw 'Browser request execution did not return a response payload.'
        }

        $result = [string]$evaluation.result.value | ConvertFrom-Json -Depth 20
        $response = [pscustomobject]@{
            StatusCode  = [int]$result.statusCode
            Ok          = ConvertFrom-PurviewBooleanValue $result.ok
            ContentType = [string]$result.contentType
            Body        = [string]$result.body
        }
        Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
        return $response
    }
    finally {
        try {
            if ($browserProcess) {
                Stop-PurviewBrowserProcess -Process $browserProcess -BrowserWebSocketUrl $browserWebSocketUrl
            }
        }
        finally {
            if ($profileLease) { $profileLease.Dispose() }
        }
    }
}
