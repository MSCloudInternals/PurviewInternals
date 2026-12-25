function Resolve-PurviewBrowserPath {
    [OutputType([string])]
    [CmdletBinding()]
    param(
        [string]$BrowserPath
    )

    if ($BrowserPath) {
        if (Test-Path -LiteralPath $BrowserPath -PathType Leaf) {
            return (Resolve-Path -LiteralPath $BrowserPath).ProviderPath
        }

        if (-not [System.Management.Automation.WildcardPattern]::ContainsWildcardCharacters($BrowserPath)) {
            $command = Get-Command $BrowserPath -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($command) {
                return $command.Source
            }
        }

        $ErrorActionPreference = 'Stop'
        throw 'The specified browser executable was not found. Check -BrowserPath.'
    }

    if ($IsLinux) {
        $statPath = Find-PurviewLinuxSystemUtility -Name 'stat'
        $readlinkPath = Find-PurviewLinuxSystemUtility -Name 'readlink'
        if ($statPath -and $readlinkPath) {
            foreach ($candidate in @(
                'microsoft-edge', 'microsoft-edge-stable', 'google-chrome', 'google-chrome-stable',
                'brave-browser', 'brave', 'chromium', 'chromium-browser'
            )) {
                foreach ($directory in @('/usr/bin', '/bin', '/usr/local/bin', '/snap/bin')) {
                    $path = "$directory/$candidate"
                    if ((Test-Path -LiteralPath $path -PathType Leaf) -and
                        (Test-PurviewLinuxSystemBrowserPath -Path $path -StatPath $statPath -ReadlinkPath $readlinkPath)) {
                        # Keep the launcher name for packaged dispatchers such as Snap.
                        return $path
                    }
                }
            }
        }

        $ErrorActionPreference = 'Stop'
        throw 'No trusted system Chromium launcher was found on Linux. Install Microsoft Edge, Google Chrome, Brave, or Chromium, or specify a trusted -BrowserPath.'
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

function Find-PurviewLinuxSystemUtility {
    param([string]$Name)

    foreach ($directory in @('/usr/bin', '/bin')) {
        $path = "$directory/$Name"
        if ([System.IO.File]::Exists($path)) {
            return $path
        }
    }
}

function Get-PurviewLinuxPathMetadata {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Preserves the existing internal function name.')]
    param([string]$Path, [string]$StatPath, [switch]$FollowLink)

    $arguments = @('-c', '%f %u', '--', $Path)
    if ($FollowLink) { $arguments = @('-L') + $arguments }
    try {
        $result = @(& $StatPath @arguments 2>$null)
        if ($LASTEXITCODE -eq 0 -and $result.Count -eq 1 -and $result[0] -match '^([0-9a-f]{1,8}) ([0-9]{1,10})$') {
            return @{
                Mode = [Convert]::ToInt32($Matches[1], 16)
                Owner = [uint32]$Matches[2]
            }
        }
    }
    catch {
        # Missing or unreadable metadata cannot establish trust.
        return
    }
}

function Get-PurviewLinuxSymlinkTarget {
    param([string]$Path, [string]$ReadlinkPath)

    try {
        $result = @(& $ReadlinkPath -- $Path 2>$null)
        if ($LASTEXITCODE -eq 0 -and $result.Count -eq 1 -and $result[0]) {
            return $result[0]
        }
    }
    catch {
        return
    }
}

function Test-PurviewLinuxSystemBrowserPath {
    param([string]$Path, [string]$StatPath, [string]$ReadlinkPath)

    $root = Get-PurviewLinuxPathMetadata -Path '/' -StatPath $StatPath
    if (-not $root -or $root.Owner -ne 0 -or ($root.Mode -band 0xf012) -ne 0x4000) {
        return $false
    }

    $directory = '/'
    $remaining = @($Path -split '/' | Where-Object { $_ })
    $links = 0
    while ($remaining.Count -gt 0) {
        $component, $remaining = $remaining
        if ($component -eq '.') { continue }
        if ($component -eq '..') {
            if ($directory -ne '/') { $directory = [System.IO.Path]::GetDirectoryName($directory) }
            continue
        }

        $location = [System.IO.Path]::Combine($directory, $component)
        $metadata = Get-PurviewLinuxPathMetadata -Path $location -StatPath $StatPath
        if (-not $metadata -or $metadata.Owner -ne 0) { return $false }
        $kind = $metadata.Mode -band 0xf000
        if ($kind -eq 0xa000) {
            $links++
            if ($links -gt 40) { return $false }
            $target = Get-PurviewLinuxSymlinkTarget -Path $location -ReadlinkPath $ReadlinkPath
            if (-not $target) { return $false }
            if ($target.StartsWith('/')) { $directory = '/' }
            $remaining = @($target -split '/' | Where-Object { $_ }) + @($remaining | Where-Object { $_ })
            continue
        }

        # Mode 0022 gives other users write access. Mode 0111 contains the execute bits.
        if ($metadata.Mode -band 0x12) { return $false }
        if (-not $remaining.Count) {
            return ($kind -eq 0x8000 -and ($metadata.Mode -band 0x49) -ne 0)
        }
        if ($kind -ne 0x4000) { return $false }
        $directory = $location
    }

    return $false
}

function Get-PurviewBrowserDefaultProfilePath {
    [CmdletBinding()]
    [OutputType([string])]
    param([switch]$Create, [switch]$SSO)

    $leaf = if ($SSO) { 'SsoProfile' } else { 'BrowserProfile' }

    if (-not $IsLinux) {
        return Join-Path $env:LOCALAPPDATA "PurviewInternals\$leaf"
    }

    $ErrorActionPreference = 'Stop'
    try {
        $idPath = Find-PurviewLinuxSystemUtility -Name 'id'
        $statPath = Find-PurviewLinuxSystemUtility -Name 'stat'
        if (-not $idPath -or -not $statPath -or -not [System.IO.Path]::IsPathFullyQualified($HOME)) {
            throw [InvalidOperationException]::new()
        }
        $identity = @(& $idPath -u 2>$null)
        if ($LASTEXITCODE -ne 0 -or $identity.Count -ne 1 -or $identity[0] -notmatch '^[0-9]{1,10}$') {
            throw [InvalidOperationException]::new()
        }
        $owner = [uint32]$identity[0]

        $configDirectory = Join-Path $HOME '.config'
        $moduleDirectory = Join-Path $configDirectory 'PurviewInternals'
        $userDataDirectory = Join-Path $moduleDirectory $leaf
        $profileDirectory = Join-Path $userDataDirectory (Get-PurviewBrowserProfileDirectoryName)

        foreach ($directory in @($HOME, $configDirectory, $moduleDirectory, $userDataDirectory, $profileDirectory)) {
            $isHome = $directory -eq $HOME
            $item = Get-Item -LiteralPath $directory -Force -ErrorAction Ignore
            # Chromium creates the named profile inside the dedicated user-data directory.
            if ($Create -and -not $item -and -not $isHome -and $directory -ne $profileDirectory) {
                if ('System.IO.UnixFileMode' -as [type]) {
                    $ownerOnly = [System.IO.UnixFileMode]'UserRead, UserWrite, UserExecute'
                    $null = [System.IO.Directory]::CreateDirectory($directory, $ownerOnly)
                }
                else {
                    $mkdir = Find-PurviewLinuxSystemUtility -Name 'mkdir'
                    $null = & $mkdir -m 700 -- $directory 2>$null
                }
                $item = Get-Item -LiteralPath $directory -Force -ErrorAction Ignore
                if (-not $item) { throw [InvalidOperationException]::new() }
            }

            if (-not $item -and -not $isHome) { continue }
            $metadata = Get-PurviewLinuxPathMetadata -Path $directory -StatPath $statPath -FollowLink:$isHome
            # Mode 0077 must be clear at the user-data boundary. Ancestors must block other users' writes.
            $disallowed = if ($directory -eq $userDataDirectory) { 0x3f } else { 0x12 }
            if (-not $metadata -or $metadata.Owner -ne $owner -or
                ($metadata.Mode -band 0xf000) -ne 0x4000 -or ($metadata.Mode -band $disallowed)) {
                throw [InvalidOperationException]::new()
            }
        }

        return $userDataDirectory
    }
    catch {
        throw [System.Management.Automation.ErrorRecord]::new(
            [System.Security.SecurityException]::new('Purview cannot verify a private, user-owned default Linux browser profile and directories without symbolic links. Use -PrivateSession or specify a new dedicated -ProfilePath.'),
            'PurviewBrowserDefaultProfileUnsafe', 'SecurityError', $null
        )
    }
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

        [string]$BrowserPath,

        [string]$UserAgent,

        [switch]$Headless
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


    if ($Headless) { $arguments = @('--headless=new') + $arguments }

    if ($UsePrivateSession) {
        $launcherName = ($BrowserPath -split '[\\/]')[-1]
        $privateArgument = if ($launcherName -in @(
                'chrome', 'chrome.exe', 'Google Chrome', 'google-chrome', 'google-chrome-stable',
                'chromium', 'chromium-browser', 'chromium.exe',
                'brave', 'brave-browser', 'brave.exe', 'Brave Browser'
            )) {
            '--incognito'
        }
        else {
            '--inprivate'
        }
        $arguments = @($privateArgument) + $arguments
    }

    if ($UserAgent) {
        $arguments = @("--user-agent=$UserAgent") + $arguments
    }

    return [string[]]($arguments + @($StartUrl))
}

function Start-PurviewBrowserOutputDrain {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Private helper called during browser sign-in.')]
    param(
        [System.Diagnostics.Process]$Process,
        [System.Threading.CancellationToken]$CancellationToken
    )

    # Drain both pipes without retaining browser diagnostics.
    $null = $Process.StandardOutput.BaseStream.CopyToAsync([System.IO.Stream]::Null, $CancellationToken)
    $null = $Process.StandardError.BaseStream.CopyToAsync([System.IO.Stream]::Null, $CancellationToken)
}

function Close-PurviewBrowserProcessResources {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Preserves the existing internal function name.')]
    param([System.Diagnostics.Process]$Process)

    $cancellation = $Process.PSObject.Properties['PurviewOutputDrainCancellation'].Value
    try {
        if ($cancellation) { $cancellation.Cancel() }
    }
    catch {
        Write-Verbose 'Browser output drain cancellation did not complete.'
    }
    finally {
        try {
            foreach ($reader in @('StandardOutput', 'StandardError')) {
                if ($Process.StartInfo."Redirect$reader") {
                    try { $Process.$reader.Dispose() }
                    catch { Write-Verbose 'A browser output reader could not be closed.' }
                }
            }
        }
        finally {
            try {
                if ($cancellation) { $cancellation.Dispose() }
            }
            finally {
                $Process.Dispose()
            }
        }
    }
}

function Start-PurviewBrowserProcess {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Private helper that launches the browser process for authentication.')]
    [CmdletBinding()]
    [OutputType([System.Diagnostics.Process])]
    param(
        [Parameter(Mandatory)]
        [string]$BrowserPath,

        [Parameter(Mandatory)]
        [string[]]$ArgumentList,

        [long]$DeadlineMilliseconds
    )

    if ($IsLinux) {
        $startInfo = [System.Diagnostics.ProcessStartInfo]::new($BrowserPath)
        $startInfo.UseShellExecute = $false
        $startInfo.WorkingDirectory = $ExecutionContext.SessionState.Path.CurrentFileSystemLocation.ProviderPath
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        foreach ($argument in $ArgumentList) {
            if (-not [string]::IsNullOrWhiteSpace($argument)) {
                $startInfo.ArgumentList.Add($argument)
            }
        }

        $ErrorActionPreference = 'Stop'
        $process = [System.Diagnostics.Process]::new()
        $handedOff = $false
        try {
            $process.StartInfo = $startInfo
            $cancellation = [System.Threading.CancellationTokenSource]::new()
            $process.PSObject.Properties.Add([System.Management.Automation.PSNoteProperty]::new('PurviewOutputDrainCancellation', $cancellation))
            if (-not $process.Start()) { throw 'The browser process did not start.' }
            Start-PurviewBrowserOutputDrain -Process $process -CancellationToken $cancellation.Token
            $handedOff = $true
            return $process
        }
        finally {
            if (-not $handedOff) {
                $started = $false
                try { $started = $process.Id -gt 0 }
                catch {
                    $global:Error.Remove($_)
                    # A Process without an associated child has no Id.
                }

                try {
                    if ($started) { Stop-PurviewBrowserProcess -Process $process -DeadlineMilliseconds $DeadlineMilliseconds }
                    else { Close-PurviewBrowserProcessResources -Process $process }
                }
                catch {
                    Write-Verbose 'Incomplete browser startup cleanup did not complete.'
                }
            }
        }
    }

    $formattedArgumentList = Format-PurviewBrowserProcessArgumentList -Arguments $ArgumentList
    return Start-Process -FilePath $BrowserPath -ArgumentList $formattedArgumentList -PassThru
}

function Get-PurviewBrowserMonotonicMilliseconds {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Preserves the existing internal function name.')]
    param()
    return [long][Math]::Floor([System.Diagnostics.Stopwatch]::GetTimestamp() * 1000.0 / [System.Diagnostics.Stopwatch]::Frequency)
}

function Get-PurviewBrowserRemainingMilliseconds {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Preserves the existing internal function name.')]
    param([long]$DeadlineMilliseconds)

    return [int][Math]::Max(0, $DeadlineMilliseconds - (Get-PurviewBrowserMonotonicMilliseconds))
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

    $deadline = (Get-PurviewBrowserMonotonicMilliseconds) + $TimeoutMilliseconds
    while (($remaining = Get-PurviewBrowserRemainingMilliseconds -DeadlineMilliseconds $deadline) -gt 0) {
        Start-Sleep -Milliseconds ([Math]::Min(100, $remaining))
        if ($Process.PSObject.Methods.Name -contains 'Refresh') {
            $Process.Refresh()
        }

        if ($Process.HasExited) {
            return $true
        }
    }

    return $false
}

function Invoke-PurviewBrowserCdpRead {
    param(
        [int]$Port,
        [ValidateSet('version', 'list')]
        [string]$Path,
        [long]$DeadlineMilliseconds
    )

    $handler = [System.Net.Http.HttpClientHandler]::new()
    $client = $null
    $response = $null
    $timeout = $null
    try {
        $handler.UseProxy = $false
        $handler.AllowAutoRedirect = $false
        $client = [System.Net.Http.HttpClient]::new($handler, $false)
        $remaining = Get-PurviewBrowserRemainingMilliseconds -DeadlineMilliseconds $DeadlineMilliseconds
        if ($remaining -le 0) {
            throw [TimeoutException]::new('The browser DevTools read timed out.')
        }

        $timeout = [System.Threading.CancellationTokenSource]::new([Math]::Min(2000, $remaining))
        $response = $client.GetAsync("http://127.0.0.1:$Port/json/$Path", $timeout.Token).GetAwaiter().GetResult()
        $null = $response.EnsureSuccessStatusCode()
        return $response.Content.ReadAsStringAsync().GetAwaiter().GetResult() | ConvertFrom-Json -Depth 20 -ErrorAction Stop
    }
    catch {
        Remove-PurviewRequestErrorRecord -Record $_
        if ($_.Exception -is [TimeoutException] -or ($timeout -and $timeout.IsCancellationRequested)) {
            throw [TimeoutException]::new('The browser DevTools read timed out.')
        }
        throw 'The browser DevTools read failed.'
    }
    finally {
        ${response}?.Dispose()
        ${timeout}?.Dispose()
        ${client}?.Dispose()
        $handler.Dispose()
    }
}

function Get-PurviewBrowserCdpVersion {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [int]$Port,

        [int]$TimeoutSeconds = 20,

        [long]$DeadlineMilliseconds
    )

    $startupDeadline = (Get-PurviewBrowserMonotonicMilliseconds) + ($TimeoutSeconds * 1000)
    if ($DeadlineMilliseconds) {
        $startupDeadline = [Math]::Min($startupDeadline, $DeadlineMilliseconds)
    }
    while ((Get-PurviewBrowserRemainingMilliseconds -DeadlineMilliseconds $startupDeadline) -gt 0) {
        try {
            return Invoke-PurviewBrowserCdpRead -Port $Port -Path version -DeadlineMilliseconds $startupDeadline
        }
        catch [System.Management.Automation.PipelineStoppedException] {
            throw
        }
        catch [OperationCanceledException] {
            throw
        }
        catch {
            $remaining = Get-PurviewBrowserRemainingMilliseconds -DeadlineMilliseconds $startupDeadline
            if ($remaining -gt 0) {
                Start-Sleep -Milliseconds ([Math]::Min(500, $remaining))
            }
        }
    }

    throw [TimeoutException]::new('The browser DevTools startup did not complete in time.')
}

function Get-PurviewBrowserTargetList {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)]
        [int]$Port,

        [long]$DeadlineMilliseconds
    )

    return @(Invoke-PurviewBrowserCdpRead -Port $Port -Path list -DeadlineMilliseconds $DeadlineMilliseconds)
}

    function Get-PurviewBrowserPreferredTargetContext {
        [CmdletBinding()]
        [OutputType([pscustomobject])]
        param(
            [Parameter(Mandatory)]
            [int]$Port,

            [string]$FallbackWebSocketUrl,

            [long]$DeadlineMilliseconds = ((Get-PurviewBrowserMonotonicMilliseconds) + 2000)
        )

        try {
            $targets = @(Get-PurviewBrowserTargetList -Port $Port -DeadlineMilliseconds $DeadlineMilliseconds)
        }
        catch [System.Management.Automation.PipelineStoppedException] {
            throw
        }
        catch [OperationCanceledException] {
            throw
        }
        catch {
            $cause = $_.Exception.GetBaseException()
            return [pscustomobject]@{
                Url            = $null
                Title          = $null
                Type           = $null
                WebSocketUrl   = $FallbackWebSocketUrl
                EndpointClosed = $cause -is [System.Net.Sockets.SocketException] -and
                    $cause.SocketErrorCode -eq [System.Net.Sockets.SocketError]::ConnectionRefused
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
                Url            = $null
                Title          = $null
                Type           = $null
                WebSocketUrl   = $FallbackWebSocketUrl
                EndpointClosed = $false
            }
        }

        return [pscustomobject]@{
            Url            = [string]$preferredTarget.url
            Title          = [string]$preferredTarget.title
            Type           = [string]$preferredTarget.type
            WebSocketUrl   = [string]$preferredTarget.webSocketDebuggerUrl
            EndpointClosed = $false
        }
    }

function Invoke-PurviewBrowserDevToolsCommand {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseLiteralInitializerForHashtable', '', Justification = 'Protocol field names require ordinal case-sensitive comparison.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$WebSocketUrl,

        [Parameter(Mandatory)]
        [string]$Method,

        [hashtable]$Params,

        [ValidateRange(1, 60000)]
        [int]$TimeoutMilliseconds = 5000,

        [long]$DeadlineMilliseconds,

        [hashtable]$ConnectionGuard
    )

    if ($DeadlineMilliseconds) {
        $TimeoutMilliseconds = [Math]::Min($TimeoutMilliseconds, (Get-PurviewBrowserRemainingMilliseconds -DeadlineMilliseconds $DeadlineMilliseconds))
        if ($TimeoutMilliseconds -le 0) {
            throw [TimeoutException]::new('The browser DevTools command timed out.')
        }
    }

    if ($ConnectionGuard) {
        Assert-PurviewConnectionNotDisconnected @ConnectionGuard
    }

    $socket = [System.Net.WebSockets.ClientWebSocket]::new()
    $deadline = [System.Threading.CancellationTokenSource]::new($TimeoutMilliseconds)
    $cancellationToken = $deadline.Token
    $dispatchStarted = $false
    $message = $null
    try {
        $null = $socket.ConnectAsync([uri]$WebSocketUrl, $cancellationToken).GetAwaiter().GetResult()
        $payload = @{
            id     = 1
            method = $Method
        }
        if ($Params) {
            $payload.params = $Params
        }

        $buffer = [System.Text.Encoding]::UTF8.GetBytes(($payload | ConvertTo-Json -Depth 10 -Compress))
        $segment = [ArraySegment[byte]]::new($buffer)
        if ($ConnectionGuard) {
            Assert-PurviewConnectionNotDisconnected @ConnectionGuard
        }
        $dispatchStarted = $true
        $null = $socket.SendAsync($segment, [System.Net.WebSockets.WebSocketMessageType]::Text, $true, $cancellationToken).GetAwaiter().GetResult()

        # One connection and one deadline cover the command and every intervening
        # event. Assemble bytes before decoding because a frame can split UTF-8.
        $receiveSegment = [ArraySegment[byte]]::new([byte[]]::new(16384))
        $message = [IO.MemoryStream]::new()
        $options = [System.Text.Json.JsonDocumentOptions]::new()
        $options.AllowDuplicateProperties = $false
        while ($true) {
            $message.SetLength(0)
            do {
                $cancellationToken.ThrowIfCancellationRequested()
                $frame = $socket.ReceiveAsync($receiveSegment, $cancellationToken).GetAwaiter().GetResult()
                if ($frame.MessageType -ne [Net.WebSockets.WebSocketMessageType]::Text) {
                    throw 'The browser DevTools command failed.'
                }
                $message.Write($receiveSegment.Array, 0, $frame.Count)
            } while (-not $frame.EndOfMessage)

            if ($ConnectionGuard) {
                Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch
            }
            $message.Position = 0
            $document = [System.Text.Json.JsonDocument]::Parse($message, $options)
            try {
                $fields = [hashtable]::new([StringComparer]::Ordinal)
                foreach ($property in $document.RootElement.EnumerateObject()) {
                    if ($property.Name -cnotin 'id', 'method', 'params', 'sessionId', 'result', 'error') {
                        throw 'The browser DevTools command failed.'
                    }
                    $fields.Add($property.Name, $property.Value)
                }
                $scoped = $fields.ContainsKey('sessionId')
                if ($scoped -and [string]::IsNullOrWhiteSpace($fields['sessionId'].GetString())) {
                    throw 'The browser DevTools command failed.'
                }
                $hasResult = $fields.ContainsKey('result')
                $hasError = $fields.ContainsKey('error')
                if (-not $fields.ContainsKey('id')) {
                    if ($hasResult -or $hasError -or -not $fields.ContainsKey('method') -or
                        [string]::IsNullOrWhiteSpace($fields['method'].GetString()) -or
                        ($fields.ContainsKey('params') -and $fields['params'].ValueKind -ne 'Object')) {
                        throw 'The browser DevTools command failed.'
                    }
                    continue
                }

                $id = $fields['id'].GetInt32()
                if ($fields.ContainsKey('method') -or $fields.ContainsKey('params') -or $hasResult -eq $hasError -or
                    ($hasResult -and $fields['result'].ValueKind -ne 'Object')) {
                    throw 'The browser DevTools command failed.'
                }
                if ($hasError) {
                    $null = $fields['error'].GetProperty('code').GetInt32()
                    if ($fields['error'].GetProperty('message').ValueKind -ne 'String') {
                        throw 'The browser DevTools command failed.'
                    }
                }
                # This single command was sent without a flattened target session.
                if ($scoped -or $id -ne $payload.id) { continue }
                if ($hasError) { throw 'The browser DevTools command failed.' }
                $reply = ConvertFrom-Json -InputObject $fields['result'].GetRawText() -Depth 20 -ErrorAction Stop
            }
            finally { $document.Dispose() }
            $cancellationToken.ThrowIfCancellationRequested()
            if ($ConnectionGuard) {
                Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch
            }
            return $reply
        }
    }
    catch [System.Management.Automation.PipelineStoppedException] {
        throw
    }
    catch {
        if ($ConnectionGuard) {
            Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch:$dispatchStarted
        }
        if ($deadline.IsCancellationRequested) {
            throw [TimeoutException]::new('The browser DevTools command timed out.')
        }
        if ($dispatchStarted) {
            throw [System.Management.Automation.ErrorRecord]::new(
                [InvalidOperationException]::new('The browser DevTools command failed.'),
                'PurviewBrowserDevToolsCommandFailed', 'ProtocolError', $null
            )
        }
        throw
    }
    finally {
        if ($message) { $message.Dispose() }
        $socket.Dispose()
        $deadline.Dispose()
    }
}

function Get-PurviewBrowserCookieJar {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)]
        [string]$WebSocketUrl,

        [long]$DeadlineMilliseconds
    )

    foreach ($method in @('Network.getAllCookies', 'Network.getCookies', 'Storage.getCookies')) {
        if ((Get-PurviewBrowserRemainingMilliseconds -DeadlineMilliseconds $DeadlineMilliseconds) -le 0) {
            break
        }
        try {
            $result = Invoke-PurviewBrowserDevToolsCommand -WebSocketUrl $WebSocketUrl -Method $method -DeadlineMilliseconds $DeadlineMilliseconds
            if ($result.cookies) {
                return @($result.cookies)
            }
        }
        catch [System.Management.Automation.PipelineStoppedException] {
            throw
        }
        catch [OperationCanceledException] {
            throw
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

        [Nullable[long]]$FirstEstsCookieObservedAtMilliseconds,

        [long]$DeadlineMilliseconds,

        [int]$PollIntervalMilliseconds
    )

    if ($SccAuthCookieValue) {
        return $true
    }

    if (-not $EstsCookie -or $null -eq $FirstEstsCookieObservedAtMilliseconds) {
        return $false
    }

    # Use the existing fallback before the next poll would spend the remaining budget.
    $graceDeadline = [Math]::Min($FirstEstsCookieObservedAtMilliseconds + 45000, $DeadlineMilliseconds - $PollIntervalMilliseconds)
    return (Get-PurviewBrowserMonotonicMilliseconds) -ge $graceDeadline
}

function Get-PurviewBrowserCookieValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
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

        [ValidateRange(0, 60000)]
        [int]$CloseTimeoutMilliseconds = 5000,

        [long]$DeadlineMilliseconds
    )

    $ErrorActionPreference = 'Stop'
    try {
        if ($DeadlineMilliseconds) {
            $CloseTimeoutMilliseconds = [Math]::Min($CloseTimeoutMilliseconds, (Get-PurviewBrowserRemainingMilliseconds -DeadlineMilliseconds $DeadlineMilliseconds))
        }
        if ($BrowserWebSocketUrl -and $CloseTimeoutMilliseconds -gt 0) {
            $closeTimer = [System.Diagnostics.Stopwatch]::StartNew()
            try {
                $null = Invoke-PurviewBrowserDevToolsCommand -WebSocketUrl $BrowserWebSocketUrl -Method 'Browser.close' -TimeoutMilliseconds $CloseTimeoutMilliseconds
            }
            catch {
                $global:Error.Remove($_)
                Write-Verbose 'Graceful browser shutdown did not complete.'
            }

            $remaining = $CloseTimeoutMilliseconds - [int]$closeTimer.ElapsedMilliseconds
            if ($remaining -gt 0 -and -not $Process.HasExited -and
                (Wait-PurviewBrowserProcessExit -Process $Process -TimeoutMilliseconds $remaining)) {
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
        $remaining = if ($DeadlineMilliseconds) {
            [Math]::Min(1000, (Get-PurviewBrowserRemainingMilliseconds -DeadlineMilliseconds $DeadlineMilliseconds))
        } else { 1000 }
        if ($remaining -gt 0) {
            $null = Wait-PurviewBrowserProcessExit -Process $Process -TimeoutMilliseconds $remaining
        }
    }
    catch {
        $global:Error.Remove($_)
        Write-Verbose 'Browser process cleanup did not complete.'
    }
    finally {
        if ($Process -is [System.Diagnostics.Process]) {
            try { Close-PurviewBrowserProcessResources -Process $Process }
            catch {
                $global:Error.Remove($_)
                Write-Verbose 'Browser process resources could not be closed.'
            }
        }
    }
}

function New-PurviewBrowserTemporaryProfile {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Private helper called during browser sign-in.')]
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

    $directory = [IO.DirectoryInfo]::new($profilePath)
    if (-not $directory.Exists -or ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'Could not create an isolated temporary browser profile.'
    }

    return $directory.FullName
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

        [string]$UserAgent,

        [switch]$SSO,

        [switch]$Visible,

        [string]$SsoTenantId
    )

    if ($SSO) {
        $ErrorActionPreference = 'Stop'
        if (-not ($IsWindows -or $IsLinux -or $IsMacOS) -or ($IsMacOS -and (-not $BrowserPath -or -not $ProfilePath))) {
            throw 'Browser SSO supports Windows and Linux, or macOS with explicit -BrowserPath and -ProfilePath.'
        }
        if ($PrivateSession -or $Username) { throw 'SSO requires a dedicated persistent profile without a username hint.' }
    }

    if ($ResetProfile) {
        # A caller's error preference must never let this invocation continue into browser setup.
        $ErrorActionPreference = 'Stop'
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [NotSupportedException]::new('Purview cannot verify ownership of persistent browser profiles. Remove -ResetProfile. Use -PrivateSession for a temporary profile or choose a new dedicated -ProfilePath.'),
            'PurviewBrowserProfileResetUnsupported', 'InvalidArgument', $null
        )
        throw $errorRecord
    }

    $startedAt = Get-PurviewBrowserMonotonicMilliseconds
    $deadline = $startedAt + ($TimeoutSeconds * 1000)
    $pollInterval = 2000
    $resolvedBrowserPath = Resolve-PurviewBrowserPath -BrowserPath $BrowserPath
    $headlessSso = $SSO -and -not $Visible
    $headlessRetry = 'Retry with -SSO -Visible to sign in and warm the dedicated profile.'
    $requiresWarmProfile = $headlessSso -and -not $IsWindows
    $useDefaultProfile = -not $PrivateSession -and -not $ProfilePath
    $requestedProfilePath = if (-not $PrivateSession) {
        if ($ProfilePath) {
            try {
                $profileProvider = $null
                $profileDrive = $null
                $profileDirectory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath(
                    $ProfilePath, [ref]$profileProvider, [ref]$profileDrive
                )
                if ($profileProvider.Name -ne 'FileSystem' -or [string]::IsNullOrEmpty($profileDirectory)) {
                    throw [ArgumentException]::new()
                }
                # FileSystem accepts either separator. The native browser expects a platform path.
                $separator = [System.IO.Path]::DirectorySeparatorChar
                $profileDirectory = $profileDirectory.Replace([char]'\', $separator).Replace([char]'/', $separator)
                if (-not [System.IO.Path]::IsPathFullyQualified($profileDirectory)) {
                    $fileSystemLocation = $ExecutionContext.SessionState.Path.CurrentFileSystemLocation.ProviderPath
                    $profileDirectory = [System.IO.Path]::GetFullPath($profileDirectory, $fileSystemLocation)
                }
                $profileDirectory
            }
            catch {
                $ErrorActionPreference = 'Stop'
                throw [System.Management.Automation.ErrorRecord]::new(
                    [ArgumentException]::new('Use -ProfilePath with a dedicated filesystem directory.'),
                    'PurviewBrowserProfilePathInvalid', 'InvalidArgument', $null
                )
            }
        }
        else {
            Get-PurviewBrowserDefaultProfilePath -SSO:$SSO
        }
    }
    $startUri = if ($SSO -and $SsoTenantId) {
        'https://purview.microsoft.com/?tid=' + [uri]::EscapeDataString($SsoTenantId)
    }
    elseif ($Username) {
        'https://purview.microsoft.com/?login_hint={0}' -f [uri]::EscapeDataString($Username)
    }
    else {
        'https://purview.microsoft.com/'
    }

    $attemptConfigurations = @(
        [pscustomobject]@{
            ProfilePath            = $requestedProfilePath
            TemporaryProfilePrefix = if ($PrivateSession) { 'PurviewInternals-Browser-' }
        }
    )

    if (-not $PrivateSession -and -not $SSO) {
        $attemptConfigurations += [pscustomobject]@{
            ProfilePath            = $null
            TemporaryProfilePrefix = 'PurviewInternals-Browser-Retry-'
        }
    }

    for ($attemptIndex = 0; $attemptIndex -lt $attemptConfigurations.Count; $attemptIndex++) {
        $attempt = $attemptConfigurations[$attemptIndex]
        $attemptProfilePath = [string]$attempt.ProfilePath
        $attemptUsesPrivateSession = [bool]$attempt.TemporaryProfilePrefix
        $profileLease = $null
        $launchAttempted = $false
        $browserProcess = $null
        $browserWebSocketUrl = $null
        $selectedSccAuth = $null
        $selectedEstsCookie = $null
        $observedCookies = @()
        $targetContext = $null
        $firstEstsCookieObservedAt = $null
        $diagnostic = [pscustomobject]@{
            Attempt = $attemptIndex + 1
            Stage = 'AttemptStart'
            ElapsedMilliseconds = 0L
        }

        try {
            if ((Get-PurviewBrowserRemainingMilliseconds -DeadlineMilliseconds $deadline) -le 0) {
                throw [TimeoutException]::new()
            }

            $diagnostic.Stage = 'ProfilePreparation'
            if ($attemptUsesPrivateSession) {
                $attemptProfilePath = New-PurviewBrowserTemporaryProfile -Prefix $attempt.TemporaryProfilePrefix
            }
            elseif ($IsLinux -and $useDefaultProfile -and -not $requiresWarmProfile) {
                $attemptProfilePath = Get-PurviewBrowserDefaultProfilePath -Create -SSO:$SSO
            }
            elseif (-not $SSO -and -not (Test-Path -LiteralPath $attemptProfilePath)) {
                $null = New-Item -Path $attemptProfilePath -ItemType Directory -Force
            }

            if ((Get-PurviewBrowserRemainingMilliseconds -DeadlineMilliseconds $deadline) -le 0) {
                throw [TimeoutException]::new()
            }
            if (-not $attemptUsesPrivateSession) {
                $diagnostic.Stage = 'ProfileLease'
                $profileLease = Open-PurviewSsoProfile -Path $attemptProfilePath -ExistingOnly:(-not $SSO -or $requiresWarmProfile) -RequireMarker:$requiresWarmProfile -ErrorAction Stop
                $diagnostic.Stage = 'ProfilePreparation'
                if ((Get-PurviewBrowserRemainingMilliseconds -DeadlineMilliseconds $deadline) -le 0) {
                    throw [TimeoutException]::new()
                }
            }
            $debugPort = Get-PurviewUnusedTcpPort
            $arguments = Get-PurviewBrowserLaunchArgumentList -UsePrivateSession:$attemptUsesPrivateSession -DebugPort $debugPort -ProfileDirectory $attemptProfilePath -StartUrl $startUri -BrowserPath $resolvedBrowserPath -UserAgent $UserAgent -Headless:$headlessSso
            if ((Get-PurviewBrowserRemainingMilliseconds -DeadlineMilliseconds $deadline) -le 0) {
                throw [TimeoutException]::new()
            }

            $diagnostic.Stage = 'BrowserLaunch'
            $launchAttempted = $true
            $browserProcess = Start-PurviewBrowserProcess -BrowserPath $resolvedBrowserPath -ArgumentList $arguments -DeadlineMilliseconds $deadline -ErrorAction Stop
            if (-not $browserProcess) {
                throw [InvalidOperationException]::new('The browser launcher returned no process.')
            }
            if ((Get-PurviewBrowserRemainingMilliseconds -DeadlineMilliseconds $deadline) -le 0) {
                throw [TimeoutException]::new()
            }
            $diagnostic.Stage = 'DevToolsStartup'
            $versionInfo = Get-PurviewBrowserCdpVersion -Port $debugPort -DeadlineMilliseconds $deadline
            $browserWebSocketUrl = [string]$versionInfo.webSocketDebuggerUrl
            $pollWebSocketUrl = $browserWebSocketUrl
            $diagnostic.Stage = 'InteractiveSignIn'
            $elapsed = (Get-PurviewBrowserMonotonicMilliseconds) - $startedAt
            Write-Verbose "Purview browser sign-in is pending at $($diagnostic.Stage) after $elapsed ms."

            while ($true) {
                $remaining = Get-PurviewBrowserRemainingMilliseconds -DeadlineMilliseconds $deadline
                if ($remaining -le 0) {
                    throw [TimeoutException]::new()
                }
                if (Test-PurviewBrowserAuthenticationCompletion -SccAuthCookieValue $selectedSccAuth -EstsCookie $selectedEstsCookie -FirstEstsCookieObservedAtMilliseconds $firstEstsCookieObservedAt -DeadlineMilliseconds $deadline -PollIntervalMilliseconds $pollInterval) {
                    break
                }

                Start-Sleep -Milliseconds ([Math]::Min($pollInterval, $remaining))
                if ((Get-PurviewBrowserRemainingMilliseconds -DeadlineMilliseconds $deadline) -le 0) {
                    throw [TimeoutException]::new()
                }

                if ($SSO) {
                    # Completion may only use evidence from the most recent eligible poll.
                    $firstEstsCookieObservedAt = $null
                    $selectedEstsCookie = $null
                    $selectedSccAuth = $null
                    $observedCookies = @()
                }
                try {
                    $targetContext = Get-PurviewBrowserPreferredTargetContext -Port $debugPort -FallbackWebSocketUrl $pollWebSocketUrl -DeadlineMilliseconds $deadline
                    if ($targetContext.EndpointClosed) {
                        break
                    }

                    if ($SSO -and ($targetContext.Type -ne 'page' -or -not $targetContext.WebSocketUrl -or
                        $targetContext.Url -notmatch '^https://(purview\.microsoft\.com|compliance\.microsoft\.com|login\.microsoftonline\.com)/')) {
                        continue
                    }
                    $pollWebSocketUrl = [string]$targetContext.WebSocketUrl
                    if ((Get-PurviewBrowserRemainingMilliseconds -DeadlineMilliseconds $deadline) -le 0) {
                        throw [TimeoutException]::new()
                    }
                    $observedCookies = @(Get-PurviewBrowserCookieJar -WebSocketUrl $pollWebSocketUrl -DeadlineMilliseconds $deadline)
                    if ($SSO) {
                        # Only pass state from the portal and its sign-in authority to bootstrap.
                        $observedCookies = @($observedCookies | Where-Object {
                            ($_.domain -in 'purview.microsoft.com', '.purview.microsoft.com' -and $_.name -notlike 'ESTS*') -or
                            ($_.domain -in 'login.microsoftonline.com', '.login.microsoftonline.com', '.microsoftonline.com' -and
                                ($_.name -notlike 'ESTS*' -or $_.name -in 'ESTSAUTH', 'ESTSAUTHPERSISTENT'))
                        })
                    }
                    $selectedSccAuth = Get-PurviewBrowserCookieValue -Cookies $observedCookies -Name 'sccauth' -DomainLike 'purview.microsoft.com'
                    if (-not $SSO) {
                        $selectedEstsCookie = Get-PurviewBestBrowserEstsCookie -Cookies $observedCookies
                        if ($selectedEstsCookie -and $null -eq $firstEstsCookieObservedAt) {
                            $firstEstsCookieObservedAt = Get-PurviewBrowserMonotonicMilliseconds
                        }
                    }
                }
                catch [System.Management.Automation.PipelineStoppedException] {
                    throw
                }
                catch [OperationCanceledException] {
                    throw
                }
                catch {
                    $elapsed = (Get-PurviewBrowserMonotonicMilliseconds) - $startedAt
                    Write-Verbose "Purview browser sign-in polling is pending at $($diagnostic.Stage) after $elapsed ms."
                }
            }

            if ($targetContext -and $targetContext.EndpointClosed) {
                $endpointGuidance = if ($headlessSso) { $headlessRetry } else { 'Check the dedicated browser window and reconnect when ready.' }
                $ErrorActionPreference = 'Stop'
                $diagnostic.ElapsedMilliseconds = [long]((Get-PurviewBrowserMonotonicMilliseconds) - $startedAt)
                throw [System.Management.Automation.ErrorRecord]::new(
                    [InvalidOperationException]::new("The browser sign-in endpoint became unavailable after $($diagnostic.ElapsedMilliseconds) ms. $endpointGuidance"),
                    'PurviewBrowserEndpointUnavailable', 'ResourceUnavailable', $diagnostic
                )
            }

            return [pscustomobject]@{
                EstsAuthCookieValue = if ($selectedEstsCookie) { [string]$selectedEstsCookie.value } else { $null }
                SccAuthCookieValue  = $selectedSccAuth
                Cookies             = [object[]]@($observedCookies)
                BrowserPath         = $resolvedBrowserPath
                SsoManaged          = $null -ne $profileLease
                ProfilePath         = if (-not $attemptUsesPrivateSession) { $attemptProfilePath }
            }
        }
        catch [System.Management.Automation.PipelineStoppedException] {
            throw
        }
        catch {
            if ($_.FullyQualifiedErrorId -like 'PurviewBrowserDefaultProfileUnsafe*' -or
                $_.FullyQualifiedErrorId -like 'PurviewBrowserEndpointUnavailable*') {
                $ErrorActionPreference = 'Stop'
                throw
            }

            $elapsed = (Get-PurviewBrowserMonotonicMilliseconds) - $startedAt
            $diagnostic.ElapsedMilliseconds = [long]$elapsed
            $cause = $_.Exception.GetBaseException()
            if ($cause -is [OperationCanceledException]) {
                throw [System.Management.Automation.ErrorRecord]::new(
                    [OperationCanceledException]::new("Purview browser sign-in was cancelled at $($diagnostic.Stage) after $elapsed ms. Reconnect when ready."),
                    'PurviewBrowserSignInCancelled', 'OperationStopped', $diagnostic
                )
            }

            $retryHint = if ($headlessSso) { $headlessRetry } else { 'Reconnect when ready.' }
            $canRecover = ($attemptIndex + 1) -lt $attemptConfigurations.Count
            if ($elapsed -ge ($TimeoutSeconds * 1000) -or
                (-not $canRecover -and $diagnostic.Stage -eq 'DevToolsStartup' -and $cause -is [TimeoutException])) {
                throw [System.Management.Automation.ErrorRecord]::new(
                    [TimeoutException]::new("Purview browser sign-in timed out at $($diagnostic.Stage) after $elapsed ms. $retryHint"),
                    'PurviewBrowserSignInTimedOut', 'OperationTimeout', $diagnostic
                )
            }

            if ($diagnostic.Stage -eq 'ProfileLease' -or ($SSO -and $diagnostic.Stage -eq 'ProfilePreparation')) {
                $ErrorActionPreference = 'Stop'
                if ($headlessSso) { throw "Headless SSO needs a closed, dedicated profile. $retryHint" }
                throw 'SSO needs a closed, dedicated profile. Use a new empty -ProfilePath or close any browser using the SSO profile.'
            }

            if ($canRecover) {
                Write-Verbose "Purview browser sign-in failed at $($diagnostic.Stage) after $elapsed ms. Temporary-profile recovery is pending."
                continue
            }

            throw [System.Management.Automation.ErrorRecord]::new(
                [InvalidOperationException]::new("Purview browser sign-in failed at $($diagnostic.Stage) after $elapsed ms. Check the browser executable and profile. $retryHint"),
                'PurviewBrowserSignInFailed', 'ConnectionError', $diagnostic
            )
        }
        finally {
            try {
                if ($browserProcess) {
                    Stop-PurviewBrowserProcess -Process $browserProcess -BrowserWebSocketUrl $browserWebSocketUrl -DeadlineMilliseconds $deadline
                }
            }
            finally {
                if ($profileLease) { $profileLease.Dispose() }
            }

            if ($attemptUsesPrivateSession -and $attemptProfilePath) {
                $cleanupWarning = $null
                if ($launchAttempted) {
                    # Launchers can detach children. Launcher exit and local endpoint refusal do not prove the directory is unused.
                    $cleanupWarning = 'PurviewTemporaryProfileRetained: Purview left a temporary profile in place after attempting launch. Close any dedicated window for this attempt before reconnecting. Run Get-Help Connect-PurviewPortal -Full for cleanup guidance.'
                }
                else {
                    try {
                        if (Test-Path -LiteralPath $attemptProfilePath -ErrorAction Stop) {
                            Remove-Item -LiteralPath $attemptProfilePath -Recurse -Force -ErrorAction Stop
                        }
                    }
                    catch {
                        $cleanupWarning = 'PurviewTemporaryProfileCleanupIncomplete: Purview could not finish removing a temporary profile before launch. Run Get-Help Connect-PurviewPortal -Full for cleanup guidance.'
                    }
                }
                if ($cleanupWarning -and $WarningPreference -ne 'Ignore') {
                    # Keep silently captured warnings available to status-only callers.
                    $warningAction = if ($WarningPreference -eq 'SilentlyContinue') { 'SilentlyContinue' } else { 'Continue' }
                    Write-Warning $cleanupWarning -WarningAction $warningAction
                }
            }
        }
    }
}

function Open-PurviewSsoProfile {
    [CmdletBinding()]
    [OutputType([System.IO.FileStream])]
    param(
        [Parameter(Mandatory)][string]$Path,
        [switch]$ExistingOnly,
        [switch]$RequireMarker
    )

    $ErrorActionPreference = 'Stop'
    $marker = [IO.Path]::Combine($Path, '.purview-sso')
    if ($ExistingOnly -and -not [IO.File]::Exists($marker)) {
        if ($RequireMarker) { throw 'The retained SSO profile marker is missing.' }
        # Ordinary Browser profiles do not participate in SSO ownership.
        return
    }

    # Never adopt an existing populated browser directory. The marker also
    # serializes SSO launches through process cleanup. Chromium owns its locks.
    $directory = if ($ExistingOnly) {
        [IO.DirectoryInfo]::new($Path)
    }
    elseif ($IsWindows) {
        [IO.Directory]::CreateDirectory($Path)
    }
    else {
        [IO.Directory]::CreateDirectory($Path, [IO.UnixFileMode]'UserRead, UserWrite, UserExecute')
    }
    if ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw 'Linked SSO profile directory.'
    }
    if ($IsLinux -and ($RequireMarker -or -not $ExistingOnly) -and
        ([IO.File]::GetUnixFileMode($Path) -band [IO.UnixFileMode]'GroupRead, GroupWrite, GroupExecute, OtherRead, OtherWrite, OtherExecute')) {
        throw 'The dedicated SSO profile directory must be private.'
    }
    $mode = [IO.FileMode]::CreateNew
    if ($ExistingOnly -or [IO.File]::Exists($marker)) {
        $markerItem = Get-Item -LiteralPath $marker -Force -ErrorAction Stop
        if (($markerItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            (-not $IsWindows -and $markerItem.UnixStat.ItemType -ne 'File')) {
            throw 'The SSO marker must be a regular file.'
        }
        $mode = [IO.FileMode]::Open
    }
    elseif (@($directory.GetFileSystemInfos()).Count) {
        throw 'Unrecognized browser profile.'
    }

    foreach ($name in 'SingletonLock', 'SingletonSocket', 'lockfile', (Get-PurviewBrowserProfileDirectoryName)) {
        foreach ($entry in $directory.GetFileSystemInfos($name)) {
            if ($name -ne (Get-PurviewBrowserProfileDirectoryName) -or
                ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                throw 'Busy or linked SSO profile.'
            }
        }
    }
    $options = [IO.FileStreamOptions]::new()
    $options.Mode = $mode
    $options.Access = [IO.FileAccess]::ReadWrite
    $options.Share = [IO.FileShare]::None
    if (-not $IsWindows -and $mode -eq [IO.FileMode]::CreateNew) {
        $options.UnixCreateMode = [IO.UnixFileMode]'UserRead, UserWrite'
    }
    return [IO.File]::Open($marker, $options)
}
