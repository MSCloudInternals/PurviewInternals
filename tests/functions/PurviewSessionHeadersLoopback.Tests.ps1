Describe 'Reusable session headers on localhost' {
    It 'drops per-call headers and retains cookies after <Surface> returns <Status>' -ForEach @(
        @{ Surface = 'Portal'; Status = '200 OK' }
        @{ Surface = 'Portal'; Status = '400 Bad Request' }
        @{ Surface = 'Proxy'; Status = '200 OK' }
        @{ Surface = 'Proxy'; Status = '400 Bad Request' }
    ) {
        $send = {
            param($Manifest, $Port, $Surface)
            $ErrorActionPreference = 'Stop'
            Import-Module $Manifest
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            try {
                $session.Proxy = [Net.WebProxy]::new()
                $session.UserAgent = 'original-agent'
                $session.Headers['x-custom'] = 'original'
                $original = $session.Headers
                $base = "http://127.0.0.1:$Port/apiproxy/di"
                $headers = @{ 'X-Tid' = 'caller'; 'x-custom' = 'override'; 'User-Agent' = 'once'; 'x-once' = 'first' }
                $failed = $false
                try {
                    $null = Invoke-PurviewRestMethod -WebSession $session -Surface $Surface -Uri "$base/first" -TenantId selected -Headers $headers
                }
                catch { $failed = $true }
                $null = Invoke-PurviewRestMethod -WebSession $session -Surface Proxy -Uri "$base/second"
                [pscustomobject]@{
                    Failed = $failed
                    Restored = [object]::ReferenceEquals($original, $session.Headers)
                    Count = $session.Headers.Count
                }
            }
            finally { $session.Dispose() }
        }

        $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
        $runner = [powershell]::Create()
        try {
            $listener.Start()
            $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
            $null = $runner.AddScript($send.ToString()).AddArgument($manifest).AddArgument($listener.LocalEndpoint.Port).AddArgument($Surface)
            $operation = $runner.BeginInvoke()
            $timeout = [timespan]::FromSeconds(8)
            $requests = foreach ($code in $Status, '200 OK') {
                $client = $listener.AcceptTcpClientAsync().WaitAsync($timeout).GetAwaiter().GetResult()
                try {
                    $stream = $client.GetStream()
                    $stream.ReadTimeout = 5000
                    $reader = [IO.StreamReader]::new($stream, [Text.Encoding]::ASCII)
                    $line = $reader.ReadLine()
                    $received = @{}
                    while ($header = $reader.ReadLine()) {
                        $name, $value = $header -split ':', 2
                        $received[$name] = $value.Trim()
                    }
                    $reply = "HTTP/1.1 $code`r`nSet-Cookie: fixture=retained; Path=/`r`nContent-Type: application/json`r`nContent-Length: 2`r`nConnection: close`r`n`r`n{}"
                    $bytes = [Text.Encoding]::ASCII.GetBytes($reply)
                    $stream.Write($bytes, 0, $bytes.Length)
                    [pscustomobject]@{ Line = $line; Headers = $received }
                }
                finally { $client.Dispose() }
            }
            $operation.AsyncWaitHandle.WaitOne($timeout) | Should -BeTrue
            $result = $runner.EndInvoke($operation)
            $result.Failed | Should -Be ($Status -like '400*')
            $result.Restored | Should -BeTrue
            $result.Count | Should -Be 1
            $query = if ($Surface -eq 'Proxy') { '?tenantid=selected' } else { '' }
            $requests[0].Line | Should -BeExactly "GET /apiproxy/di/first$query HTTP/1.1"
            $requests[0].Headers.tenantid | Should -BeExactly 'selected'
            $requests[0].Headers['x-tid'] | Should -BeExactly 'caller'
            $requests[0].Headers['x-custom'] | Should -BeExactly 'override'
            $requests[0].Headers['User-Agent'] | Should -BeExactly 'once'
            $requests[1].Line | Should -BeExactly 'GET /apiproxy/di/second HTTP/1.1'
            foreach ($name in 'tenantid', 'x-tid', 'x-once') {
                $requests[1].Headers.ContainsKey($name) | Should -BeFalse
            }
            $requests[1].Headers['x-custom'] | Should -BeExactly 'original'
            $requests[1].Headers['User-Agent'] | Should -BeExactly 'original-agent'
            $requests[1].Headers.Cookie | Should -BeExactly 'fixture=retained'
        }
        finally {
            $listener.Stop()
            $runner.Dispose()
        }
    }
}
