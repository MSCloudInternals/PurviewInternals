function Resolve-PurviewBrowserPath {
    [CmdletBinding()]
    param(
        [string]$BrowserPath
    )

    if ($BrowserPath) {
        if (Test-Path -LiteralPath $BrowserPath -PathType Leaf) {
            return (Resolve-Path -LiteralPath $BrowserPath).ProviderPath
        }

        $command = Get-Command $BrowserPath -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($command) {
            return $command.Source
        }

        throw "Browser executable '$BrowserPath' was not found."
    }

    foreach ($candidate in @(
        'msedge.exe',
        'chrome.exe',
        'brave.exe',
        'chromium.exe',
        'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
        'C:\Program Files\Microsoft\Edge\Application\msedge.exe',
        'C:\Program Files\Google\Chrome\Application\chrome.exe',
        'C:\Program Files (x86)\Google\Chrome\Application\chrome.exe'
    )) {
        $command = Get-Command $candidate -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($command) {
            return $command.Source
        }

        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            return (Resolve-Path -LiteralPath $candidate).ProviderPath
        }
    }

    throw 'No supported Chromium-based browser was found. Install Microsoft Edge, Google Chrome, Brave, or specify -BrowserPath.'
}

function Get-PurviewBrowserDefaultProfilePath {
    [CmdletBinding()]
    [OutputType([string])]
    param()

    return Join-Path $env:LOCALAPPDATA 'PurviewInternals\BrowserProfile'
}

function Get-PurviewBrowserProfileDirectoryName {
    [CmdletBinding()]
    [OutputType([string])]
    param()

    return 'Default'
}

function Get-PurviewUnusedTcpPort {
    [CmdletBinding()]
    [OutputType([int])]
    param()

    $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
    try {
        $listener.Start()
        return ([System.Net.IPEndPoint]$listener.LocalEndpoint).Port
    }
    finally {
        $listener.Stop()
    }
}

function Format-PurviewBrowserProcessArgumentList {
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)]
        [string[]]$Arguments
    )

    return [string[]]@(
        foreach ($argument in $Arguments) {
            if ([string]::IsNullOrWhiteSpace($argument)) {
                continue
            }

            if ($argument -match '^(--[^=]+=)(.*)$') {
                $argumentPrefix = $Matches[1]
                $argumentValue = $Matches[2]

                if ($argumentValue -match '[\s"]') {
                    $escapedValue = $argumentValue.Replace('"', '\"')
                    $argumentPrefix + '"' + $escapedValue + '"'
                    continue
                }

                $argument
                continue
            }

            if ($argument -match '[\s"]') {
                $escapedArgument = $argument.Replace('"', '\"')
                '"' + $escapedArgument + '"'
                continue
            }

            $argument
        }
    )
}

function Get-PurviewBrowserLaunchArgumentList {
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)]
        [bool]$UsePrivateSession,

        [Parameter(Mandatory)]
        [int]$DebugPort,

        [Parameter(Mandatory)]
        [string]$ProfileDirectory,

        [Parameter(Mandatory)]
        [string]$StartUrl,

        [string]$UserAgent
    )

    $arguments = @(
        "--remote-debugging-port=$DebugPort",
        "--user-data-dir=$ProfileDirectory",
        "--profile-directory=$(Get-PurviewBrowserProfileDirectoryName)",
        '--new-window',
        '--no-first-run',
        '--no-default-browser-check',
        '--disable-default-apps'
    )

    if ($UsePrivateSession) {
        $arguments = @('--inprivate') + $arguments
    }

    if ($UserAgent) {
        $arguments = @("--user-agent=$UserAgent") + $arguments
    }

    return [string[]]($arguments + @($StartUrl))
}

function Start-PurviewBrowserProcess {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Private helper that launches the browser process for authentication.')]
    [CmdletBinding()]
    [OutputType([System.Diagnostics.Process])]
    param(
        [Parameter(Mandatory)]
        [string]$BrowserPath,

        [Parameter(Mandatory)]
        [string[]]$ArgumentList
    )

    $formattedArgumentList = Format-PurviewBrowserProcessArgumentList -Arguments $ArgumentList
    return Start-Process -FilePath $BrowserPath -ArgumentList $formattedArgumentList -PassThru
}

function Wait-PurviewBrowserProcessExit {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [object]$Process,

        [int]$TimeoutMilliseconds = 5000
    )

    if ($Process.PSObject.Methods.Name -contains 'WaitForExit') {
        return [bool]$Process.WaitForExit($TimeoutMilliseconds)
    }

    $deadline = (Get-Date).AddMilliseconds($TimeoutMilliseconds)
    do {
        Start-Sleep -Milliseconds 100

        if ($Process.PSObject.Methods.Name -contains 'Refresh') {
            $Process.Refresh()
        }

        if ($Process.HasExited) {
            return $true
        }
    } while ((Get-Date) -lt $deadline)

    return $false
}

function Get-PurviewBrowserCdpVersion {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [int]$Port,

        [int]$TimeoutSeconds = 20
    )

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $versionUri = "http://127.0.0.1:$Port/json/version"

    do {
        try {
            return Invoke-RestMethod -Uri $versionUri -Method Get -ErrorAction Stop
        }
        catch {
            Start-Sleep -Milliseconds 500
        }
    } while ((Get-Date) -lt $deadline)

    throw "Timed out waiting for the browser DevTools endpoint on port $Port."
}

    function Get-PurviewBrowserTargetList {
        [CmdletBinding()]
        [OutputType([object[]])]
        param(
            [Parameter(Mandatory)]
            [int]$Port
        )

        return @(Invoke-RestMethod -Uri "http://127.0.0.1:$Port/json/list" -Method Get -ErrorAction Stop)
    }

    function Get-PurviewBrowserPreferredTargetContext {
        [CmdletBinding()]
        [OutputType([pscustomobject])]
        param(
            [Parameter(Mandatory)]
            [int]$Port,

            [string]$FallbackWebSocketUrl
        )

        try {
            $targets = @(Get-PurviewBrowserTargetList -Port $Port)
        }
        catch {
            return [pscustomobject]@{
                Url          = $null
                Title        = $null
                Type         = $null
                WebSocketUrl = $FallbackWebSocketUrl
            }
        }

        $preferredTarget = @(
            $targets | Where-Object { $_.type -eq 'page' -and $_.url -like 'https://purview.microsoft.com/*' -and $_.webSocketDebuggerUrl }
            $targets | Where-Object { $_.type -eq 'page' -and $_.url -like 'https://compliance.microsoft.com/*' -and $_.webSocketDebuggerUrl }
            $targets | Where-Object { $_.type -eq 'page' -and $_.url -like 'https://login.microsoftonline.com/*' -and $_.webSocketDebuggerUrl }
            $targets | Where-Object { $_.type -eq 'page' -and $_.url -like 'https://*' -and $_.webSocketDebuggerUrl }
            $targets | Where-Object { $_.type -eq 'page' -and $_.url -like 'http://*' -and $_.webSocketDebuggerUrl }
            $targets | Where-Object { $_.type -eq 'page' -and $_.webSocketDebuggerUrl }
        ) | Where-Object { $_ } | Select-Object -First 1

        if (-not $preferredTarget) {
            return [pscustomobject]@{
                Url          = $null
                Title        = $null
                Type         = $null
                WebSocketUrl = $FallbackWebSocketUrl
            }
        }

        return [pscustomobject]@{
            Url          = [string]$preferredTarget.url
            Title        = [string]$preferredTarget.title
            Type         = [string]$preferredTarget.type
            WebSocketUrl = [string]$preferredTarget.webSocketDebuggerUrl
        }
    }

    function Format-PurviewBrowserTargetDescription {
        [CmdletBinding()]
        [OutputType([string])]
        param(
            [string]$Url,

            [string]$Title
        )

        if ([string]::IsNullOrWhiteSpace($Url)) {
            return $null
        }

        if ([string]::IsNullOrWhiteSpace($Title)) {
            return $Url
        }

        return "$Title [$Url]"
    }
function Invoke-PurviewBrowserDevToolsCommand {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$WebSocketUrl,

        [Parameter(Mandatory)]
        [string]$Method,

        [hashtable]$Params
    )

    $socket = [System.Net.WebSockets.ClientWebSocket]::new()
    $cancellationToken = [System.Threading.CancellationToken]::None
    try {
        $socket.ConnectAsync([uri]$WebSocketUrl, $cancellationToken).GetAwaiter().GetResult()
        $payload = @{
            id     = 1
            method = $Method
        }
        if ($Params) {
            $payload.params = $Params
        }

        $buffer = [System.Text.Encoding]::UTF8.GetBytes(($payload | ConvertTo-Json -Depth 10 -Compress))
        $segment = [ArraySegment[byte]]::new($buffer)
        $socket.SendAsync($segment, [System.Net.WebSockets.WebSocketMessageType]::Text, $true, $cancellationToken).GetAwaiter().GetResult()

        $receiveBuffer = New-Object byte[] 16384
        $builder = New-Object System.Text.StringBuilder
        do {
            $receiveSegment = [ArraySegment[byte]]::new($receiveBuffer)
            $result = $socket.ReceiveAsync($receiveSegment, $cancellationToken).GetAwaiter().GetResult()
            if ($result.Count -gt 0) {
                $null = $builder.Append([System.Text.Encoding]::UTF8.GetString($receiveBuffer, 0, $result.Count))
            }
        } while (-not $result.EndOfMessage)

        $message = $builder.ToString() | ConvertFrom-Json -Depth 20
        if ($message.error) {
            throw "Chrome DevTools method '$Method' failed: $($message.error.message)"
        }

        return $message.result
    }
    finally {
        if ($socket.State -eq [System.Net.WebSockets.WebSocketState]::Open) {
            $socket.CloseAsync([System.Net.WebSockets.WebSocketCloseStatus]::NormalClosure, 'done', $cancellationToken).GetAwaiter().GetResult()
        }
        $socket.Dispose()
    }
}

function Get-PurviewBrowserCookieJar {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)]
        [string]$WebSocketUrl
    )

    foreach ($method in @('Network.getAllCookies', 'Network.getCookies', 'Storage.getCookies')) {
        try {
            $result = Invoke-PurviewBrowserDevToolsCommand -WebSocketUrl $WebSocketUrl -Method $method
            if ($result.cookies) {
                return @($result.cookies)
            }
        }
        catch {
            continue
        }
    }

    return @()
}

function Get-PurviewBestBrowserEstsCookie {
    [CmdletBinding()]
    param(
        [object[]]$Cookies
    )

    if ($null -eq $Cookies -or $Cookies.Count -eq 0) {
        return $null
    }

    $estsCookies = @($Cookies | Where-Object { $_.name -like 'ESTS*' -and $_.value })
    if (-not $estsCookies) {
        return $null
    }

    $preferredCookie = @($estsCookies | Where-Object { $_.name -eq 'ESTSAUTHPERSISTENT' } | Select-Object -First 1)[0]
    if ($preferredCookie) {
        return $preferredCookie
    }

    return @($estsCookies | Sort-Object { ([string]$_.value).Length } -Descending | Select-Object -First 1)[0]
}

function Test-PurviewBrowserAuthenticationCompletion {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [string]$SccAuthCookieValue,

        [object]$EstsCookie,

        [Nullable[datetime]]$FirstEstsCookieObservedAt,

        [datetime]$Deadline,

        [int]$PortalCookieGracePeriodSeconds = 45
    )

    if ($SccAuthCookieValue) {
        return $true
    }

    if (-not $EstsCookie -or -not $FirstEstsCookieObservedAt) {
        return $false
    }

    $portalCookieGraceDeadline = ([datetime]$FirstEstsCookieObservedAt).AddSeconds($PortalCookieGracePeriodSeconds)
    if ($portalCookieGraceDeadline -gt $Deadline) {
        $portalCookieGraceDeadline = $Deadline
    }

    return (Get-Date) -ge $portalCookieGraceDeadline
}

function Get-PurviewBrowserCookieValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object[]]$Cookies,

        [Parameter(Mandatory)]
        [string]$Name,

        [string]$DomainLike
    )

    return @(
        $Cookies | Where-Object {
            $_.name -eq $Name -and
            (-not $DomainLike -or [string]$_.domain -like "*$DomainLike*") -and
            -not [string]::IsNullOrWhiteSpace([string]$_.value)
        }
    ) | Select-Object -ExpandProperty value -First 1
}

function Stop-PurviewBrowserProcess {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Private helper that closes the dedicated browser process launched for authentication.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Process,

        [string]$BrowserWebSocketUrl,

        [int]$CloseTimeoutMilliseconds = 5000
    )

    if ($BrowserWebSocketUrl) {
        $browserCloseSucceeded = $false
        try {
            $null = Invoke-PurviewBrowserDevToolsCommand -WebSocketUrl $BrowserWebSocketUrl -Method 'Browser.close'
            $browserCloseSucceeded = $true
        }
        catch {
            Write-Verbose "Graceful browser shutdown failed: $($_.Exception.Message)"
        }

        if (
            -not $Process.HasExited -and
            (Wait-PurviewBrowserProcessExit -Process $Process -TimeoutMilliseconds $CloseTimeoutMilliseconds)
        ) {
            return
        }

        if ($browserCloseSucceeded) {
            Start-Sleep -Milliseconds 500
            return
        }
    }

    if ($Process.PSObject.Methods.Name -contains 'Refresh') {
        $Process.Refresh()
    }

    if ($Process.HasExited) {
        return
    }

    if ($Process.PSObject.Methods.Name -contains 'Refresh') {
        $Process.Refresh()
    }

    if ($Process.HasExited) {
        return
    }

    Stop-Process -Id $Process.Id -Force -ErrorAction SilentlyContinue
    $null = Wait-PurviewBrowserProcessExit -Process $Process -TimeoutMilliseconds 1000
}

function New-PurviewBrowserTemporaryProfile {
    param(
        [Parameter(Mandatory)]
        [string]$Prefix
    )

    # Create the directory atomically with owner-only permissions on Unix, even under a shared temp root.
    if ([System.IO.Directory].GetMethod('CreateTempSubdirectory', [type[]]@([string]))) {
        return [System.IO.Directory]::CreateTempSubdirectory($Prefix).FullName
    }

    $temporaryRoot = [System.IO.Path]::GetTempPath()
    if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
        $profilePath = Join-Path $temporaryRoot ($Prefix + [guid]::NewGuid().ToString('N'))
        $directory = New-Item -Path $profilePath -ItemType Directory -ErrorAction Stop
        return $directory.FullName
    }

    # Older PowerShell runtimes on Unix can create the same private directory with mktemp.
    $mktemp = Get-Command mktemp -CommandType Application -ErrorAction Stop | Select-Object -First 1
    $template = Join-Path $temporaryRoot ($Prefix + 'XXXXXXXXXXXX')
    $profilePath = & $mktemp.Source -d $template
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($profilePath)) {
        throw 'Could not create an isolated temporary browser profile.'
    }

    return $profilePath
}

function Invoke-PurviewBrowserAuthentication {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '')]
    [CmdletBinding()]
    param(
        [string]$Username,

        [ValidateRange(30, 1800)]
        [int]$TimeoutSeconds = 300,

        [string]$BrowserPath,

        [string]$ProfilePath,

        [switch]$ResetProfile,

        [switch]$PrivateSession,

        [string]$UserAgent
    )

    $resolvedBrowserPath = Resolve-PurviewBrowserPath -BrowserPath $BrowserPath
    $requestedProfilePath = if (-not $PrivateSession) {
        if ($ProfilePath) {
            $ProfilePath
        }
        else {
            Get-PurviewBrowserDefaultProfilePath
        }
    }
    $startUri = if ($Username) {
        'https://purview.microsoft.com/?login_hint={0}' -f [uri]::EscapeDataString($Username)
    }
    else {
        'https://purview.microsoft.com/'
    }

    $attemptConfigurations = @(
        [pscustomobject]@{
            ProfilePath            = $requestedProfilePath
            TemporaryProfilePrefix = if ($PrivateSession) { 'PurviewInternals-Browser-' }
            Description            = if ($PrivateSession) { 'temporary private browser session' } else { 'configured browser profile' }
        }
    )

    if (-not $PrivateSession) {
        $attemptConfigurations += [pscustomobject]@{
            ProfilePath            = $null
            TemporaryProfilePrefix = 'PurviewInternals-Browser-Retry-'
            Description            = 'temporary recovery browser session'
        }
    }

    $lastFailure = $null

    for ($attemptIndex = 0; $attemptIndex -lt $attemptConfigurations.Count; $attemptIndex++) {
        $attempt = $attemptConfigurations[$attemptIndex]
        $attemptProfilePath = [string]$attempt.ProfilePath
        $attemptUsesPrivateSession = [bool]$attempt.TemporaryProfilePrefix
        $browserProcess = $null
        $browserWebSocketUrl = $null
        $selectedSccAuth = $null
        $selectedEstsCookie = $null
        $observedCookies = @()
        $firstEstsCookieObservedAt = $null
        $lastObservedTargetDescription = $null

        try {
            if ($attemptUsesPrivateSession) {
                $attemptProfilePath = New-PurviewBrowserTemporaryProfile -Prefix $attempt.TemporaryProfilePrefix
            }
            else {
                if ($ResetProfile -and (Test-Path -LiteralPath $attemptProfilePath)) {
                    Remove-Item -LiteralPath $attemptProfilePath -Recurse -Force
                }

                if (-not (Test-Path -LiteralPath $attemptProfilePath)) {
                    $null = New-Item -Path $attemptProfilePath -ItemType Directory -Force
                }
            }

            $debugPort = Get-PurviewUnusedTcpPort
            $arguments = Get-PurviewBrowserLaunchArgumentList -UsePrivateSession:$attemptUsesPrivateSession -DebugPort $debugPort -ProfileDirectory $attemptProfilePath -StartUrl $startUri -UserAgent $UserAgent

            $browserProcess = Start-PurviewBrowserProcess -BrowserPath $resolvedBrowserPath -ArgumentList $arguments
            $versionInfo = Get-PurviewBrowserCdpVersion -Port $debugPort -TimeoutSeconds 20
            $browserWebSocketUrl = [string]$versionInfo.webSocketDebuggerUrl
            $deadline = (Get-Date).AddSeconds($TimeoutSeconds)

            while ((Get-Date) -lt $deadline) {
                Start-Sleep -Seconds 2

                if ($browserProcess.PSObject.Methods.Name -contains 'Refresh') {
                    $browserProcess.Refresh()
                }

                try {
                    $targetContext = Get-PurviewBrowserPreferredTargetContext -Port $debugPort -FallbackWebSocketUrl $browserWebSocketUrl
                    $browserWebSocketUrl = [string]$targetContext.WebSocketUrl
                    $currentTargetDescription = Format-PurviewBrowserTargetDescription -Url $targetContext.Url -Title $targetContext.Title
                    if ($currentTargetDescription -and $currentTargetDescription -ne $lastObservedTargetDescription) {
                        $lastObservedTargetDescription = $currentTargetDescription
                        Write-Verbose "Observed browser page: $currentTargetDescription"
                    }

                    $observedCookies = @(Get-PurviewBrowserCookieJar -WebSocketUrl $browserWebSocketUrl)
                    $selectedSccAuth = Get-PurviewBrowserCookieValue -Cookies $observedCookies -Name 'sccauth' -DomainLike 'purview.microsoft.com'
                    $selectedEstsCookie = Get-PurviewBestBrowserEstsCookie -Cookies $observedCookies

                    if ($selectedEstsCookie -and -not $firstEstsCookieObservedAt) {
                        $firstEstsCookieObservedAt = Get-Date
                    }
                }
                catch {
                    if ($browserProcess.HasExited) {
                        $message = 'The browser window was closed before the browser sign-in completed.'
                        if ($lastObservedTargetDescription) {
                            $message += " Last observed browser page: $lastObservedTargetDescription"
                        }

                        throw $message
                    }

                    Write-Verbose "Cookie polling failed: $($_.Exception.Message)"
                    continue
                }

                if (Test-PurviewBrowserAuthenticationCompletion -SccAuthCookieValue $selectedSccAuth -EstsCookie $selectedEstsCookie -FirstEstsCookieObservedAt $firstEstsCookieObservedAt -Deadline $deadline) {
                    break
                }
            }

            if (-not $selectedSccAuth -and -not $selectedEstsCookie) {
                $message = 'Browser sign-in did not yield a Purview sccauth cookie or reusable ESTS cookie before the timeout expired.'
                if ($lastObservedTargetDescription) {
                    $message += " Last observed browser page: $lastObservedTargetDescription"
                }

                throw $message
            }

            return [pscustomobject]@{
                EstsAuthCookieValue = if ($selectedEstsCookie) { [string]$selectedEstsCookie.value } else { $null }
                SccAuthCookieValue  = $selectedSccAuth
                Cookies             = [object[]]@($observedCookies)
                BrowserPath         = $resolvedBrowserPath
                ProfilePath         = $attemptProfilePath
            }
        }
        catch {
            $lastFailure = $_
            $hasRetryAttempt = ($attemptIndex + 1) -lt $attemptConfigurations.Count
            if ($hasRetryAttempt) {
                Write-Verbose "Browser authentication attempt using $($attempt.Description) failed: $($_.Exception.Message)"
                Write-Verbose "Retrying browser authentication with $($attemptConfigurations[$attemptIndex + 1].Description)."
                continue
            }

            throw
        }
        finally {
            if ($browserProcess) {
                Stop-PurviewBrowserProcess -Process $browserProcess -BrowserWebSocketUrl $browserWebSocketUrl
            }

            if ($attemptUsesPrivateSession -and $attemptProfilePath -and (Test-Path -LiteralPath $attemptProfilePath)) {
                Start-Sleep -Milliseconds 500
                Remove-Item -LiteralPath $attemptProfilePath -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }

    if ($lastFailure) {
        throw $lastFailure
    }
}
