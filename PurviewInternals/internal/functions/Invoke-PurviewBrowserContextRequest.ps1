function Invoke-PurviewBrowserContextRequest {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]$Uri,

        [ValidateSet('Get', 'Post', 'Put', 'Patch', 'Delete')]
        [string]$Method = 'Get',

        [string]$StartUrl = 'https://purview.microsoft.com/',

        [hashtable]$Headers,

        [string]$Body,

        [string]$BrowserPath,

        [string]$ProfilePath,

        [string]$UserAgent,

        [ValidateRange(10, 300)]
        [int]$TimeoutSeconds = 120
    )

    $disconnectEpoch = $script:purviewDisconnectEpoch
    $resolvedBrowserPath = Resolve-PurviewBrowserPath -BrowserPath $BrowserPath
    $resolvedProfilePath = if (-not [string]::IsNullOrWhiteSpace($ProfilePath)) {
        $ProfilePath
    }
    else {
        Get-PurviewBrowserDefaultProfilePath
    }

    if (-not (Test-Path -LiteralPath $resolvedProfilePath -PathType Container)) {
        throw "The browser profile path '$resolvedProfilePath' was not found."
    }

    $debugPort = Get-PurviewUnusedTcpPort
    $arguments = Get-PurviewBrowserLaunchArgumentList -UsePrivateSession:$false -DebugPort $debugPort -ProfileDirectory $resolvedProfilePath -StartUrl $StartUrl -UserAgent $UserAgent
    $browserProcess = $null
    $browserWebSocketUrl = $null

    try {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch
        $browserProcess = Start-PurviewBrowserProcess -BrowserPath $resolvedBrowserPath -ArgumentList $arguments
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch
        $versionInfo = Get-PurviewBrowserCdpVersion -Port $debugPort -TimeoutSeconds 20
        $browserWebSocketUrl = [string]$versionInfo.webSocketDebuggerUrl
        $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
        $pageWebSocketUrl = $null

        do {
            Start-Sleep -Seconds 2
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch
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

        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch
        $evaluation = Invoke-PurviewBrowserDevToolsCommand -WebSocketUrl $pageWebSocketUrl -Method 'Runtime.evaluate' -DisconnectEpoch $disconnectEpoch -Params @{
            expression    = $expression
            awaitPromise  = $true
            returnByValue = $true
        }

        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -AfterDispatch
        if ($evaluation.exceptionDetails) {
            throw "Browser request execution failed: $($evaluation.exceptionDetails.text)"
        }

        if (-not $evaluation.result -or [string]::IsNullOrWhiteSpace([string]$evaluation.result.value)) {
            throw 'Browser request execution did not return a response payload.'
        }

        $result = [string]$evaluation.result.value | ConvertFrom-Json -Depth 20
        $response = [pscustomobject]@{
            StatusCode  = [int]$result.statusCode
            Ok          = [bool]$result.ok
            ContentType = [string]$result.contentType
            Body        = [string]$result.body
        }
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -AfterDispatch
        return $response
    }
    finally {
        if ($browserProcess) {
            Stop-PurviewBrowserProcess -Process $browserProcess -BrowserWebSocketUrl $browserWebSocketUrl
        }
    }
}
