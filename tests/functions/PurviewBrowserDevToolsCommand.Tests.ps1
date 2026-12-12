Describe 'Single-command DevTools acknowledgment' {
    InModuleScope PurviewInternals {
        It 'handles <Case> on one loopback connection' -ForEach @(
            @{ Case = 'matching response' }
            @{ Case = 'empty acknowledgment'; Empty = $true }
            @{ Case = 'event followed by close'; First = '{"method":"Fixture.event"}'; Close = $true; Reject = $true }
            @{ Case = 'event first'; First = '{"method":"Fixture.changed","params":{"id":1}}' }
            @{ Case = 'wrong ID first'; First = '{"id":2,"result":{"label":"other"}}' }
            @{ Case = 'unrelated error first'; First = '{"id":3,"error":{"code":-1,"message":"other"}}' }
            @{ Case = 'different session first'; First = '{"sessionId":"other","id":1,"result":{}}' }
            @{ Case = 'fragmented UTF-8'; Split = $true }
            @{ Case = 'intervening events cannot renew the deadline'; Expire = $true }
            @{ Case = 'peer close'; Close = $true; Reject = $true }
            @{ Case = 'binary message'; Binary = $true; Reject = $true }
            @{ Case = 'malformed JSON'; First = '{"id":1,"result":canary}'; Reject = $true }
            @{ Case = 'singleton array'; First = '[{"id":1,"result":{}}]'; Reject = $true }
            @{ Case = 'string ID'; First = '{"id":"1","result":{}}'; Reject = $true }
            @{ Case = 'duplicate ID'; First = '{"id":2,"id":1,"result":{}}'; Reject = $true }
            @{ Case = 'ambiguous ID'; First = '{"id":1,"ID":2,"result":{}}'; Reject = $true }
            @{ Case = 'missing ID'; First = '{"result":{}}'; Reject = $true }
            @{ Case = 'missing result'; First = '{"id":1}'; Reject = $true }
            @{ Case = 'null result'; First = '{"id":1,"result":null}'; Reject = $true }
            @{ Case = 'invalid event'; First = '{"method":"Fixture.changed","params":true}'; Reject = $true }
            @{ Case = 'mixed envelope'; First = '{"method":"Fixture.changed","id":1,"result":{}}'; Reject = $true }
            @{ Case = 'command error'; First = '{"id":1,"error":{"code":-1,"message":"canary"}}'; Reject = $true }
        ) {
            $port = Get-PurviewUnusedTcpPort
            $listener = [Net.HttpListener]::new()
            $listener.Prefixes.Add("http://127.0.0.1:$port/")
            $server = [powershell]::Create()
            try {
                $listener.Start()
                $fixture = @{
                    First = $First; Close = $Close; Binary = $Binary
                    Split = $Split; Expire = $Expire; Reject = $Reject; Empty = $Empty
                    Received = $false; Sent = 0
                }
                $null = $server.AddScript({
                    param($Listener, $Fixture)
                    $ErrorActionPreference = 'Stop'
                    $context = $Listener.GetContextAsync().WaitAsync([timespan]::FromSeconds(5)).GetAwaiter().GetResult()
                    $socket = $context.AcceptWebSocketAsync([NullString]::Value).GetAwaiter().GetResult().WebSocket
                    $timer = [Threading.CancellationTokenSource]::new(5000)
                    try {
                        $buffer = [ArraySegment[byte]]::new([byte[]]::new(1024))
                        $frame = $socket.ReceiveAsync($buffer,$timer.Token).GetAwaiter().GetResult()
                        $request = [Text.Encoding]::UTF8.GetString($buffer.Array,0,$frame.Count) | ConvertFrom-Json
                        $Fixture.Received = $request.id -eq 1 -and $request.method -ceq 'Fixture.ping'
                        if ($Fixture.Expire) {
                            $eventBytes = [ArraySegment[byte]]::new([Text.Encoding]::UTF8.GetBytes('{"method":"Fixture.event"}'))
                            for ($i = 0; $i -lt 20; $i++) {
                                try { $null = $socket.SendAsync($eventBytes,'Text',$true,$timer.Token).GetAwaiter().GetResult() }
                                catch { return } # Expected once the client deadline closes the socket.
                                $Fixture.Sent++
                                Start-Sleep -Milliseconds 80
                            }
                        }
                        if ($Fixture.First) {
                            $firstBytes = [ArraySegment[byte]]::new([Text.Encoding]::UTF8.GetBytes($Fixture.First))
                            $null = $socket.SendAsync($firstBytes,'Text',$true,$timer.Token).GetAwaiter().GetResult()
                            if ($Fixture.Reject -and -not $Fixture.Close) { return }
                        }
                        if ($Fixture.Close) {
                            $null = $socket.CloseOutputAsync('NormalClosure','canary',$timer.Token).GetAwaiter().GetResult()
                            return
                        }
                        $bytes = [Text.Encoding]::UTF8.GetBytes('{"id":1,"result":{"label":"matched","items":[1,2],"text":"☃"}}')
                        if ($Fixture.Empty) { $bytes = [Text.Encoding]::UTF8.GetBytes('{"id":1,"result":{}}') }
                        $type = if ($Fixture.Binary) { 'Binary' } else { 'Text' }
                        $offset = 0
                        if ($Fixture.Split) {
                            $offset = [Array]::IndexOf($bytes, [byte]0xe2) + 1
                            $part = [ArraySegment[byte]]::new($bytes,0,$offset)
                            $null = $socket.SendAsync($part,$type,$false,$timer.Token).GetAwaiter().GetResult()
                        }
                        $last = [ArraySegment[byte]]::new($bytes,$offset,$bytes.Length-$offset)
                        $null = $socket.SendAsync($last,$type,$true,$timer.Token).GetAwaiter().GetResult()
                    }
                    finally { $socket.Dispose(); $timer.Dispose() }
                }).AddArgument($listener).AddArgument($fixture)
                $pending = $server.BeginInvoke()
                $arguments = @{ WebSocketUrl = "ws://127.0.0.1:$port/"; Method = 'Fixture.ping'; TimeoutMilliseconds = 4000 }
                if ($Expire) { $arguments.DeadlineMilliseconds = (Get-PurviewBrowserMonotonicMilliseconds) + 650 }
                $timer = [Diagnostics.Stopwatch]::StartNew()
                $failure = $reply = $null
                try { $reply = Invoke-PurviewBrowserDevToolsCommand @arguments }
                catch { $failure = $_ }
                $timer.Stop()
                $null = $server.EndInvoke($pending)
                $server.HadErrors | Should -BeFalse
                $fixture.Received | Should -BeTrue
                if ($Expire) {
                    $fixture.Sent | Should -BeGreaterThan 1
                    $failure.Exception | Should -BeOfType ([TimeoutException])
                    $failure.Exception.Message | Should -BeExactly 'The browser DevTools command timed out.'
                    $timer.ElapsedMilliseconds | Should -BeLessThan 1500
                }
                elseif ($Reject) {
                    $reply | Should -BeNullOrEmpty
                    $failure.Exception.Message | Should -BeExactly 'The browser DevTools command failed.'
                    $failure.Exception.InnerException | Should -BeNullOrEmpty
                    $failure.TargetObject | Should -BeNullOrEmpty
                }
                else {
                    $failure | Should -BeNullOrEmpty
                    @($reply).Count | Should -Be 1
                    if ($Empty) {
                        @($reply.PSObject.Properties).Count | Should -Be 0
                        return
                    }
                    $reply.label | Should -BeExactly 'matched'
                    $reply.items | Should -Be @(1,2)
                    $reply.text | Should -BeExactly '☃'
                }
            }
            finally {
                $listener.Close()
                $server.Dispose()
            }
        }
    }
}
