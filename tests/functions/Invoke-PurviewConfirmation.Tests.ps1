BeforeAll {
    if (-not ('PurviewConfirmationTestHost' -as [type])) {
        Add-Type -Path (Join-Path $PSScriptRoot '../assets/PurviewConfirmationTestHost.cs') -ErrorAction Stop
    }

    $manifest = Join-Path $PSScriptRoot '../../PurviewInternals/PurviewInternals.psd1'
    $setup = {
        param($Manifest)
        $module = Import-Module $Manifest -PassThru -ErrorAction Stop
        $global:firstSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
        $global:secondSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
        foreach ($session in @($firstSession, $secondSession)) {
            $session.Cookies.Add([System.Net.Cookie]::new('sccauth', 'synthetic', '/', 'purview.microsoft.com'))
            $session.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'synthetic', '/', 'purview.microsoft.com'))
        }
        $global:firstTenant = '11111111-1111-1111-1111-111111111111'
        $global:secondTenant = '22222222-2222-2222-2222-222222222222'
        $global:fixtureReads = 0
        $global:fixtureWrites = 0
        $global:fixtureReadUsedFirst = $false
        $global:fixtureWriteUsedFirst = $false
        $global:fixtureWriteKeptPreflight = $false

        $null = Connect-PurviewPortal -WebSession $firstSession -TenantId $firstTenant -SkipValidation -ErrorAction Stop
        & $module {
            function script:Invoke-WebRequest {
                [CmdletBinding()]
                param($Uri, $Method, $WebSession, $Headers, $Body, $ContentType, $MaximumRetryCount, $MaximumRedirection, $SkipHttpErrorCheck)
                if ($Uri -like '*/InvokeCommand') {
                    $global:fixtureWrites++
                    $global:fixtureWriteUsedFirst = $Uri -like "*/$global:firstTenant/*" -and
                        [object]::ReferenceEquals($WebSession.Cookies, $global:firstSession.Cookies)
                    $parameters = ($Body | ConvertFrom-Json).CmdletInput.Parameters
                    $global:fixtureWriteKeptPreflight = if ($parameters.PSObject.Properties['AggregationTimeWindowForDlpAlerts']) {
                        $parameters.AggregationTimeWindowForDlpAlerts -eq '27'
                    }
                    else {
                        @($parameters.EndpointDlpGlobalSettingsPsws | Where-Object { $_ -match 'preserved-from-first' }).Count -eq 1
                    }
                    return [pscustomobject]@{ StatusCode = 200; Content = '{}'; Headers = @{ 'Content-Type' = 'application/json' } }
                }

                $global:fixtureReads++
                if ($global:fixtureReads -eq 1) {
                    $global:fixtureReadUsedFirst = [object]::ReferenceEquals($WebSession, $global:firstSession)
                }
                $record = @{
                    IsUserBaseDlpAlertAggregationEnabled = $false
                    AggregationTimeWindowForDlpAlerts = 27
                    SpoQuarantineFileSettings = @{
                        SpoQuarantineLocation = 'https://example.test/old'
                        SpoQuarantineText = 'synthetic preflight message'
                    }
                    EndpointDlpGlobalSettingsPsws = @(
                        '{"Value":"/synthetic/already-present","Setting":"MacPathExclusion"}'
                        '{"Value":"preserved-from-first","Setting":"FixtureSetting"}'
                    )
                }
                [pscustomobject]@{
                    StatusCode = 200
                    Content = @{ ResultData = @($record) } | ConvertTo-Json -Depth 8 -Compress
                    Headers = @{ 'Content-Type' = 'application/json' }
                }
            }
        }
    }

    $alertCommand = 'Set-PurviewDlpAlertAggregationSetting -Enabled $true'
    $quarantineCommand = "Set-PurviewDlpFileQuarantineSetting -Location 'https://example.test/new'"
    $setPathCommand = "Set-PurviewEndpointDlpPathExclusion -Platform Mac -Path '/synthetic/new'"
    $removePathCommand = "Remove-PurviewEndpointDlpPathExclusion -Platform Mac -Path '/synthetic/already-present'"
    $reconnect = '$null = Connect-PurviewPortal -WebSession $secondSession -TenantId $secondTenant -SkipValidation -ErrorAction Stop'
}

Describe 'Purview mutations across native confirmation' {
    It 'stops <Command> after <Change> during native confirmation' -ForEach @(
        @{ Command = 'alert aggregation'; Change = 'disconnect and reconnect'; CommandName = 'alertCommand'; Disconnect = $true; ErrorId = 'PurviewPortalDisconnected' }
        @{ Command = 'alert aggregation'; Change = 'ordinary reconnect'; CommandName = 'alertCommand'; ErrorId = 'PurviewPortalConnectionChanged' }
        @{ Command = 'alert aggregation'; Change = 'reconnect with the same WebRequestSession'; CommandName = 'alertCommand'; ReuseSession = $true; ErrorId = 'PurviewPortalConnectionChanged' }
        @{ Command = 'file quarantine'; Change = 'ordinary reconnect'; CommandName = 'quarantineCommand'; ErrorId = 'PurviewPortalConnectionChanged' }
        @{ Command = 'path exclusion set'; Change = 'disconnect and reconnect'; CommandName = 'setPathCommand'; Disconnect = $true; ErrorId = 'PurviewPortalDisconnected' }
        @{ Command = 'path exclusion remove'; Change = 'ordinary reconnect'; CommandName = 'removePathCommand'; ErrorId = 'PurviewPortalConnectionChanged' }
    ) {
        $callback = $reconnect
        if ($ReuseSession) { $callback = $callback.Replace('$secondSession', '$firstSession') }
        if ($Disconnect) { $callback = '$null = Disconnect-PurviewPortal; ' + $callback }
        $confirmationHost = [PurviewConfirmationTestHost]::new($callback, 0)
        $runspace = [runspacefactory]::CreateRunspace($confirmationHost)
        $runner = [powershell]::Create()
        try {
            $runspace.Open()
            $runner.Runspace = $runspace
            $null = $runner.AddScript($setup.ToString()).AddArgument($manifest).Invoke()
            $runner.HadErrors | Should -BeFalse
            $runner.Commands.Clear()
            $null = $runner.AddScript((Get-Variable $CommandName -ValueOnly) + ' -Confirm -PassThru -ErrorAction Ignore')
            $output = @()
            $invocationFailure = $null
            try { $output = @($runner.Invoke()) }
            catch { $invocationFailure = $_.Exception }

            $confirmationHost.PromptCount | Should -Be 1
            $state = $runspace.SessionStateProxy
            $state.GetVariable('fixtureReadUsedFirst') | Should -BeTrue
            $state.GetVariable('fixtureReads') | Should -Be 1
            $state.GetVariable('fixtureWrites') | Should -Be 0
            $output | Should -BeNullOrEmpty
            $errorIds = @($runner.Streams.Error.FullyQualifiedErrorId)
            while ($invocationFailure) {
                if ($invocationFailure -is [System.Management.Automation.IContainsErrorRecord]) {
                    $errorIds += $invocationFailure.ErrorRecord.FullyQualifiedErrorId
                }
                $invocationFailure = $invocationFailure.InnerException
            }
            ($errorIds -join ' ') | Should -Match $ErrorId
            $runner.Commands.Clear()
            $null = $runner.AddScript('(Get-PurviewConnection).TenantId -eq $secondTenant')
            @($runner.Invoke())[0] | Should -BeTrue
        }
        finally {
            $runner.Dispose()
            $runspace.Dispose()
        }
    }

    It 'honors <Decision> without a connection change' -ForEach @(
        @{ Decision = 'Yes'; Choice = 0; WriteCount = 1 }
        @{ Decision = 'No'; Choice = 2; WriteCount = 0 }
    ) {
        $confirmationHost = [PurviewConfirmationTestHost]::new('', $Choice)
        $runspace = [runspacefactory]::CreateRunspace($confirmationHost)
        $runner = [powershell]::Create()
        try {
            $runspace.Open()
            $runner.Runspace = $runspace
            $null = $runner.AddScript($setup.ToString()).AddArgument($manifest).Invoke()
            $runner.HadErrors | Should -BeFalse
            $runner.Commands.Clear()
            $null = $runner.AddScript($alertCommand + ' -Confirm -PassThru -ErrorAction Stop')
            @($runner.Invoke()).Count | Should -Be 1
            $runner.HadErrors | Should -BeFalse
            $confirmationHost.PromptCount | Should -Be 1
            $state = $runspace.SessionStateProxy
            $state.GetVariable('fixtureReads') | Should -Be 2
            $state.GetVariable('fixtureWrites') | Should -Be $WriteCount
            if ($WriteCount) {
                $state.GetVariable('fixtureWriteUsedFirst') | Should -BeTrue
                $state.GetVariable('fixtureWriteKeptPreflight') | Should -BeTrue
            }
        }
        finally {
            $runner.Dispose()
            $runspace.Dispose()
        }
    }
}
