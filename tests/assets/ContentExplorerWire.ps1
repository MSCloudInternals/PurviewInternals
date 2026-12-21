function Test-ContentExplorerWire {
    param([ValidateSet('Activity', 'SavedQuery')]$Operation, [switch]$Fail)

    # Send through the real web cmdlet. Substitute only the destination origin.
    $send = {
        param($Manifest, $Port, $Operation)
        $ErrorActionPreference = 'Stop'
        $module = Import-Module $Manifest -PassThru
        & $module {
            param($Port)
            $script:fixturePort = $Port
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession.Headers['TenantId'] = 'other'
            $script:purviewPortalSession.Headers['Client-Type'] = 'purview'
            $script:purviewPortalSession.Headers['x-tid'] = 'other'
            $script:purviewPortalSession.Cookies.SetCookies([uri]'https://purview.microsoft.com', 'XSRF-TOKEN=fixture; Path=/')
            function script:Test-PurviewConnectionRefreshRequired { $false }
            function script:Invoke-WebRequest {
                [CmdletBinding()]
                param([uri]$Uri, $Method, $WebSession, $Headers, $Body, $ContentType, $MaximumRedirection, [switch]$SkipHttpErrorCheck)
                if ($Uri.GetLeftPart('Authority') -cne 'https://purview.microsoft.com') { throw 'Unexpected origin.' }
                $PSBoundParameters.Uri = "http://127.0.0.1:$script:fixturePort" + $Uri.PathAndQuery
                Microsoft.PowerShell.Utility\Invoke-WebRequest @PSBoundParameters -NoProxy -ConnectionTimeoutSeconds 5 -OperationTimeoutSeconds 5
            }
        } $Port
        $session = & $module { $script:purviewPortalSession }
        $original = $session.Headers
        $tenant = '11111111-1111-1111-1111-111111111111'
        try {
            $result = if ($Operation -eq 'Activity') {
                Search-PurviewActivityExplorer -TenantId $tenant -AsPage -PageSize 5 -StartTime ([datetime]'2026-01-01T00:00:00Z') -EndTime ([datetime]'2026-01-02T00:00:00Z')
            }
            else { Get-PurviewMipSavedQuery -TenantId $tenant -Raw }
            $success = $null -ne $result
        }
        catch {
            if ($_.Exception.Data.StatusCode -ne 500) { throw }
            $success = $false
            $redacted = $_.FullyQualifiedErrorId -like 'PurviewPageRequestFailed*' -and
                $_.Exception.Data.StatusCode -eq 500 -and ($_ | Out-String) -notmatch 'private-fixture|11111111|OrganizationalUnitRoot'
        }
        finally {
            $restored = [object]::ReferenceEquals($session.Headers, $original) -and $session.Headers['tenantid'] -eq 'other' -and $session.Headers['x-tid'] -eq 'other' -and $session.Headers['client-type'] -eq 'purview'
            $session.Dispose()
        }
        [pscustomobject]@{ Success = $success; Restored = $restored; Redacted = $redacted }
    }
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $runner = [powershell]::Create()
    try {
        $listener.Start()
        $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
        $null = $runner.AddScript($send.ToString()).AddArgument($manifest).AddArgument($listener.LocalEndpoint.Port).AddArgument($Operation)
        $task = $runner.BeginInvoke()
        $timeout = [timespan]::FromSeconds(10)
        $client = $listener.AcceptTcpClientAsync().WaitAsync($timeout).GetAwaiter().GetResult()
        try {
            $stream = $client.GetStream()
            $stream.ReadTimeout = 5000
            $reader = [IO.StreamReader]::new($stream, [Text.Encoding]::ASCII)
            $request = $reader.ReadLine()
            $headers = @{}
            while ($line = $reader.ReadLine()) {
                $name, $value = $line -split ':', 2
                $headers[$name] = $value.Trim()
            }
            $body = [char[]]::new([int]$headers['Content-Length'])
            $reader.ReadBlock($body, 0, $body.Length) | Should -Be $body.Length
            $status = if ($Fail) { '500 Internal Server Error' } else { '200 OK' }
            $json = if ($Fail) { '{"error":"private-fixture"}' } else { '{"ResultData":[],"LastPage":true}' }
            $reply = "HTTP/1.1 $status`r`nContent-Type: application/json`r`nContent-Length: $($json.Length)`r`nConnection: close`r`n`r`n$json"
            $bytes = [Text.Encoding]::ASCII.GetBytes($reply)
            $stream.Write($bytes, 0, $bytes.Length)
        }
        finally { $client.Dispose() }
        $task.AsyncWaitHandle.WaitOne($timeout) | Should -BeTrue
        $receipt = $runner.EndInvoke($task)
        $listener.Pending() | Should -BeFalse
        $receipt.Restored | Should -BeTrue
        $receipt.Success | Should -Be (-not $Fail)
        if ($Fail) { $receipt.Redacted | Should -BeTrue }
        $tenant = '11111111-1111-1111-1111-111111111111'
        $headers['x-tid'] | Should -BeExactly $tenant
        $headers['x-clientpage'] | Should -BeExactly 'dataclassificationcontentexplorer@mip'
        $headers.Referer | Should -BeExactly "https://purview.microsoft.com/informationprotection/dataclassification/contentexplorer?tid=$tenant"
        $headers.ContainsKey('tenantid') | Should -BeFalse
        $headers.ContainsKey('client-type') | Should -BeFalse
        $headers['request-id'] | Should -Not -BeNullOrEmpty
        $headers['request-context'] | Should -Not -BeNullOrEmpty
        [pscustomobject]@{ Line = $request; Body = $body -join '' }
    }
    finally {
        $listener.Stop()
        $runner.Dispose()
    }
}
