[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The tests inspect fixture state in the isolated runspace after each invocation.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'The offline transport stub accepts the same arguments as the replaced command.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'The runspace callbacks and Pester fixtures consume variables across scriptblock boundaries.')]
param()

BeforeAll {
    if (-not ('PurviewConfirmationTestHost' -as [type])) {
        Add-Type -Path (Join-Path $PSScriptRoot '../assets/PurviewConfirmationTestHost.cs') -ErrorAction Stop
    }

    $manifest = Join-Path $PSScriptRoot '../../PurviewInternals/PurviewInternals.psd1'
    $setup = {
        param($Manifest, [bool]$JitEnabled, [string]$SwitchAt)
        $module = Import-Module $Manifest -PassThru -ErrorAction Stop
        $global:firstSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
        $global:secondSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
        foreach ($session in @($firstSession, $secondSession)) {
            $session.Cookies.Add([System.Net.Cookie]::new('sccauth', 'synthetic', '/', 'purview.microsoft.com'))
            $session.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'synthetic', '/', 'purview.microsoft.com'))
        }
        $global:firstTenant = '11111111-1111-1111-1111-111111111111'
        $global:secondTenant = '22222222-2222-2222-2222-222222222222'
        $global:fixtureJitEnabled = $JitEnabled
        $global:fixtureSwitchAt = $SwitchAt
        $global:fixtureReads = 0
        $global:fixtureWrites = 0
        $global:fixtureReadUsedFirst = $false
        $global:fixtureWriteUsedFirst = $false
        $global:fixtureWriteKeptPreflight = $false

        $null = Connect-PurviewPortal -WebSession $firstSession -TenantId $firstTenant -SkipValidation -ErrorAction Stop
        & $module {
            function script:Invoke-WebRequest {
                [CmdletBinding()]
                param($Uri, $Method, $WebSession, $Headers, $Body, $ContentType, $MaximumRetryCount, $MaximumRedirection, $SkipHttpErrorCheck, $ConnectionTimeoutSeconds, $OperationTimeoutSeconds)
                $isDiagnostics = $Uri -like '*/logCollectionsSetting'
                $isWrite = $Uri -like '*/InvokeCommand' -or ($isDiagnostics -and $Method -eq 'Post')
                if ($isWrite) {
                    $global:fixtureWrites++
                    $global:fixtureWriteUsedFirst = if ($isDiagnostics) {
                        [object]::ReferenceEquals($WebSession, $global:firstSession)
                    }
                    else {
                        $Uri -like "*/$global:firstTenant/*" -and
                            [object]::ReferenceEquals($WebSession.Cookies, $global:firstSession.Cookies)
                    }
                    $cmdletInput = ($Body | ConvertFrom-Json).CmdletInput
                    $global:fixtureCmdletName = $cmdletInput.CmdletName
                    $parameters = $cmdletInput.Parameters
                    $global:fixtureWriteKeptPreflight = if ($isDiagnostics) {
                        ($Body | ConvertFrom-Json).isEnabled -eq $true
                    }
                    elseif ($parameters.PSObject.Properties['AggregationTimeWindowForDlpAlerts']) {
                        $parameters.AggregationTimeWindowForDlpAlerts -eq '27'
                    }
                    else {
                        @($parameters.EndpointDlpGlobalSettingsPsws | Where-Object { $_ -match 'preserved-from-first' }).Count -eq 1
                    }
                    if ($global:fixtureSwitchAt -eq 'Write') {
                        $null = Connect-PurviewPortal -WebSession $global:secondSession -TenantId $global:secondTenant -SkipValidation -ErrorAction Stop
                    }
                    if ($global:fixtureSwitchAt -in 'Refresh', 'RefreshFailure') {
                        $script:purviewPortalConnection.ClientVersion = ''
                    }
                    $content = if ($isDiagnostics) { '{"isEnabled":true}' } else { '{}' }
                    return [pscustomobject]@{ StatusCode = 200; Content = $content; Headers = @{ 'Content-Type' = 'application/json' } }
                }

                $global:fixtureReads++
                if ($global:fixtureReads -eq 1) {
                    $global:fixtureReadUsedFirst = [object]::ReferenceEquals($WebSession, $global:firstSession)
                }
                if ($Uri -eq 'https://purview.microsoft.com/') {
                    if ($global:fixtureSwitchAt -eq 'Refresh') {
                        $null = Connect-PurviewPortal -WebSession $global:secondSession -TenantId $global:secondTenant -SkipValidation -ErrorAction Stop
                    }
                    throw 'Synthetic refresh failure'
                }
                if ($global:fixtureSwitchAt -eq "Read$global:fixtureReads") {
                    $null = Connect-PurviewPortal -WebSession $global:secondSession -TenantId $global:secondTenant -SkipValidation -ErrorAction Stop
                }
                if ($isDiagnostics) {
                    return [pscustomobject]@{
                        StatusCode = 200
                        Content = '{"isEnabled":false}'
                        Headers = @{ 'Content-Type' = 'application/json' }
                    }
                }

                $record = @{
                    Name = 'synthetic-first'
                    Guid = '33333333-3333-3333-3333-333333333333'
                    Identity = 'synthetic-first'
                    State = 'Active'
                    Enabled = $global:fixtureJitEnabled
                    EndpointDlpLocation = @('All')
                    DlpPrinterGroupsPsws = @('{"groupName":"synthetic-printers","printers":["fixture"]}')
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
    It 'stops <Command> after <Change>' -ForEach @(
        @{ Command = 'alert aggregation'; Change = 'disconnect and reconnect'; CommandName = 'alertCommand'; Disconnect = $true; ErrorId = 'PurviewPortalDisconnected' }
        @{ Command = 'alert aggregation'; Change = 'ordinary reconnect'; CommandName = 'alertCommand'; ErrorId = 'PurviewPortalConnectionChanged' }
        @{ Command = 'alert aggregation'; Change = 'reconnect with the same WebRequestSession'; CommandName = 'alertCommand'; ReuseSession = $true; ErrorId = 'PurviewPortalConnectionChanged' }
        @{ Command = 'file quarantine'; Change = 'ordinary reconnect'; CommandName = 'quarantineCommand'; ErrorId = 'PurviewPortalConnectionChanged' }
        @{ Command = 'path exclusion set'; Change = 'disconnect and reconnect'; CommandName = 'setPathCommand'; Disconnect = $true; ErrorId = 'PurviewPortalDisconnected' }
        @{ Command = 'path exclusion remove'; Change = 'ordinary reconnect'; CommandName = 'removePathCommand'; ErrorId = 'PurviewPortalConnectionChanged' }
        @{ Command = 'PolicyConfig setting'; Change = 'ordinary reconnect'; Expression = 'Set-PurviewEndpointDlpAuditFileActivitySetting -Enabled $true'; ErrorId = 'PurviewPortalConnectionChanged' }
        @{ Command = 'PolicyConfig readback'; Change = 'ordinary reconnect followed by No'; Choice = 2; Expression = 'Set-PurviewEndpointDlpAuditFileActivitySetting -Enabled $true'; ErrorId = 'PurviewPortalConnectionChanged' }
        @{ Command = 'PolicyConfig group removal'; Change = 'ordinary reconnect'; Expression = 'Remove-PurviewEndpointDlpPrinterGroup -Name synthetic-printers'; NoPassThru = $true; ErrorId = 'PurviewPortalConnectionChanged' }
        @{ Command = 'advanced classification setting'; Change = 'disconnect and reconnect'; Expression = 'Set-PurviewEndpointDlpAdvancedClassificationSetting -Enabled $true'; Disconnect = $true; ErrorId = 'PurviewPortalDisconnected' }
        @{ Command = 'JIT enable'; Change = 'ordinary reconnect'; Expression = 'Set-PurviewEndpointDlpJustInTimeProtectionSetting -Enabled $true'; ErrorId = 'PurviewPortalConnectionChanged' }
        @{ Command = 'JIT disable'; Change = 'ordinary reconnect'; Expression = 'Set-PurviewEndpointDlpJustInTimeProtectionSetting -Enabled $false'; JitEnabled = $true; ErrorId = 'PurviewPortalConnectionChanged' }
        @{ Command = 'JIT removal'; Change = 'ordinary reconnect'; Expression = 'Remove-PurviewEndpointDlpJustInTimeProtectionSetting'; JitEnabled = $true; ErrorId = 'PurviewPortalConnectionChanged' }
        @{ Command = 'page request diagnostics'; Change = 'ordinary reconnect'; Expression = 'Set-PurviewEndpointDlpOnDemandDiagnosticsSetting -Enabled $true'; ErrorId = 'PurviewPortalConnectionChanged' }
        @{ Command = 'Information Barriers policy disable'; Change = 'ordinary reconnect'; Expression = 'Disable-PurviewInformationBarrierPolicy -Identity synthetic-first'; ErrorId = 'PurviewPortalConnectionChanged' }
        @{ Command = 'Information Barriers policy removal'; Change = 'ordinary reconnect'; Expression = 'Remove-PurviewInformationBarrierPolicy -Identity synthetic-first'; NoPassThru = $true; ErrorId = 'PurviewPortalConnectionChanged' }
        @{ Command = 'Information Barriers segment removal'; Change = 'ordinary reconnect'; Expression = 'Remove-PurviewInformationBarrierSegment -Identity synthetic-first'; NoPassThru = $true; ErrorId = 'PurviewPortalConnectionChanged' }
        @{ Command = 'adaptive scope removal'; Change = 'ordinary reconnect'; Expression = 'Remove-PurviewAdaptiveScope -Identity synthetic-first'; NoPassThru = $true; ErrorId = 'PurviewPortalConnectionChanged' }
        @{ Command = 'advanced classification setting'; Change = 'reconnect in first read'; Expression = 'Set-PurviewEndpointDlpAdvancedClassificationSetting -Enabled $true'; SwitchAt = 'Read1'; PromptCount = 0; ErrorId = 'PurviewPortalConnectionChanged' }
        @{ Command = 'PolicyConfig setting'; Change = 'reconnect after write dispatch'; Expression = 'Set-PurviewEndpointDlpAuditFileActivitySetting -Enabled $true'; SwitchAt = 'Write'; WriteCount = 1; ErrorId = 'PurviewPortalConnectionChanged' }
        @{ Command = 'PolicyConfig setting'; Change = 'reconnect during readback'; Expression = 'Set-PurviewEndpointDlpAuditFileActivitySetting -Enabled $true'; SwitchAt = 'Read2'; ReadCount = 2; WriteCount = 1; ErrorId = 'PurviewPortalConnectionChanged' }
    ) {
        $callback = if ($SwitchAt) { '' } else { $reconnect }
        $expectedReads = if ($null -ne $ReadCount) { $ReadCount } else { 1 }
        $expectedPrompts = if ($null -ne $PromptCount) { $PromptCount } else { 1 }
        if ($ReuseSession) { $callback = $callback.Replace('$secondSession', '$firstSession') }
        if ($Disconnect) { $callback = '$null = Disconnect-PurviewPortal; ' + $callback }
        $confirmationHost = [PurviewConfirmationTestHost]::new($callback, [int]$Choice)
        $runspace = [runspacefactory]::CreateRunspace($confirmationHost)
        $runner = [powershell]::Create()
        try {
            $runspace.Open()
            $runner.Runspace = $runspace
            $null = $runner.AddScript($setup.ToString()).AddArgument($manifest).AddArgument([bool]$JitEnabled).AddArgument($SwitchAt).Invoke()
            $runner.HadErrors | Should -BeFalse
            $runner.Commands.Clear()
            $invocation = if ($Expression) { $Expression } else { Get-Variable $CommandName -ValueOnly }
            $invocation += ' -Confirm -ErrorAction Ignore'
            if (-not $NoPassThru) { $invocation += ' -PassThru' }
            $null = $runner.AddScript($invocation)
            $output = @()
            $invocationFailure = $null
            try { $output = @($runner.Invoke()) }
            catch { $invocationFailure = $_.Exception }

            $confirmationHost.PromptCount | Should -Be $expectedPrompts
            $state = $runspace.SessionStateProxy
            $state.GetVariable('fixtureReadUsedFirst') | Should -BeTrue
            $state.GetVariable('fixtureReads') | Should -Be $expectedReads
            $state.GetVariable('fixtureWrites') | Should -Be ([int]$WriteCount)
            $output | Should -BeNullOrEmpty
            $errorIds = @($runner.Streams.Error.FullyQualifiedErrorId)
            $errorMessages = @($runner.Streams.Error.Exception.Message)
            while ($invocationFailure) {
                if ($invocationFailure -is [System.Management.Automation.IContainsErrorRecord]) {
                    $errorIds += $invocationFailure.ErrorRecord.FullyQualifiedErrorId
                    $errorMessages += $invocationFailure.ErrorRecord.Exception.Message
                }
                $invocationFailure = $invocationFailure.InnerException
            }
            ($errorIds -join ' ') | Should -Match $ErrorId
            if ($WriteCount) { ($errorMessages -join ' ') | Should -Match 'request was already attempted' }
            $runner.Commands.Clear()
            $null = $runner.AddScript('(Get-PurviewConnection).TenantId -eq $secondTenant')
            @($runner.Invoke())[0] | Should -BeTrue
        }
        finally {
            $runner.Dispose()
            $runspace.Dispose()
        }
    }

    It 'honors <Decision> for <Context> without a connection change' -ForEach @(
        @{ Context = 'alert aggregation'; Decision = 'Yes'; Choice = 0; WriteCount = 1; PromptCount = 1 }
        @{ Context = 'alert aggregation'; Decision = 'No'; Choice = 2; WriteCount = 0; PromptCount = 1 }
        @{ Context = 'PolicyConfig'; Decision = 'Yes'; Choice = 0; WriteCount = 1; PromptCount = 1; Expression = 'Set-PurviewEndpointDlpAuditFileActivitySetting -Enabled $true' }
        @{ Context = 'PolicyConfig'; Decision = 'No'; Choice = 2; WriteCount = 0; PromptCount = 1; Expression = 'Set-PurviewEndpointDlpAuditFileActivitySetting -Enabled $true' }
        @{ Context = 'page diagnostics'; Decision = 'Yes'; Choice = 0; WriteCount = 1; PromptCount = 1; ReadCount = 1; Expression = 'Set-PurviewEndpointDlpOnDemandDiagnosticsSetting -Enabled $true' }
        @{ Context = 'PolicyConfig'; Decision = 'WhatIf'; Choice = 0; WriteCount = 0; PromptCount = 0; Expression = 'Set-PurviewEndpointDlpAuditFileActivitySetting -Enabled $true' }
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
            $invocation = if ($Expression) { $Expression } else { $alertCommand }
            $invocation += if ($Decision -eq 'WhatIf') { ' -WhatIf' } else { ' -Confirm' }
            $null = $runner.AddScript($invocation + ' -PassThru -ErrorAction Stop')
            @($runner.Invoke()).Count | Should -Be 1
            $runner.HadErrors | Should -BeFalse
            $confirmationHost.PromptCount | Should -Be $PromptCount
            $state = $runspace.SessionStateProxy
            $expectedReads = if ($null -ne $ReadCount) { $ReadCount } else { 2 }
            $state.GetVariable('fixtureReads') | Should -Be $expectedReads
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

Describe 'Native confirmation without a preflight read for <AdminCommand>' -ForEach @(
    @{ AdminCommand = 'Remove-DlpComplianceRule'; Expression = 'Remove-PurviewDlpComplianceRule -Identity synthetic-first' }
    @{ AdminCommand = 'New-AdaptiveScope'; Expression = 'New-PurviewAdaptiveScope -Name synthetic-first -RawQuery synthetic -PassThru' }
    @{ AdminCommand = 'New-InformationBarrierPolicy'; Expression = 'New-PurviewInformationBarrierPolicy -Name synthetic-first -AssignedSegment A -SegmentsBlocked B -PassThru' }
    @{ AdminCommand = 'New-OrganizationSegment'; Expression = 'New-PurviewInformationBarrierSegment -Name synthetic-first -UserGroupFilter synthetic -PassThru' }
    @{ AdminCommand = 'Start-InformationBarrierPoliciesApplication'; Expression = 'Start-PurviewInformationBarrierPolicyApplication' }
) {
    It 'handles <Scenario>' -ForEach @(
        @{ Scenario = 'reconnect during confirmation'; ErrorId = 'PurviewPortalConnectionChanged' }
        @{ Scenario = 'same-tenant reconnect during confirmation'; SameTenant = $true; ErrorId = 'PurviewPortalConnectionChanged' }
        @{ Scenario = 'disconnect and reconnect during confirmation'; Disconnect = $true; ErrorId = 'PurviewPortalDisconnected' }
        @{ Scenario = 'reconnect during dispatch'; SwitchAt = 'Write'; ErrorId = 'PurviewPortalConnectionChanged'; Writes = 1 }
        if ($AdminCommand -like 'New-*') {
            @{ Scenario = 'reconnect during readback refresh'; SwitchAt = 'Refresh'; ErrorId = 'PurviewPortalConnectionChanged'; Writes = 1; Reads = 1 }
            @{ Scenario = 'readback refresh failure on original connection'; SwitchAt = 'RefreshFailure'; ErrorId = 'PurviewConnectionRefreshFailed'; Writes = 1; Reads = 1 }
            @{ Scenario = 'reconnect during readback'; SwitchAt = 'Read1'; ErrorId = 'PurviewPortalConnectionChanged'; Writes = 1; Reads = 1 }
        }
        @{ Scenario = 'approval on the original connection'; Writes = 1 }
        @{ Scenario = 'declined confirmation'; Choice = 2 }
    ) {
        $callback = if ($ErrorId -and -not $SwitchAt) { $reconnect } else { '' }
        if ($SameTenant) { $callback = '$secondTenant = $firstTenant; ' + $callback }
        if ($Disconnect) { $callback = '$null = Disconnect-PurviewPortal; ' + $callback }
        $confirmationHost = [PurviewConfirmationTestHost]::new($callback, [int]$Choice)
        $runspace = [runspacefactory]::CreateRunspace($confirmationHost)
        $runner = [powershell]::Create()
        try {
            $runspace.Open()
            $runner.Runspace = $runspace
            $null = $runner.AddScript($setup.ToString()).AddArgument($manifest).AddArgument($false).AddArgument($SwitchAt).Invoke()
            $runner.HadErrors | Should -BeFalse
            $runner.Commands.Clear()
            $null = $runner.AddScript('try { ' + $Expression + ' -Confirm -ErrorAction Ignore } catch { $global:failure = $_ }')
            $output = @($runner.Invoke())
            $runner.Streams.Error | Should -BeNullOrEmpty
            $confirmationHost.PromptCount | Should -Be 1
            $state = $runspace.SessionStateProxy
            $state.GetVariable('fixtureWrites') | Should -Be ([int]$Writes)
            if ($Writes) {
                $state.GetVariable('fixtureWriteUsedFirst') | Should -BeTrue
                $state.GetVariable('fixtureCmdletName') | Should -Be $AdminCommand
            }
            $failure = $state.GetVariable('failure')
            if ($ErrorId) {
                $failure.FullyQualifiedErrorId | Should -Match $ErrorId
                if ($SwitchAt -eq 'RefreshFailure') {
                    $failure.Exception.Message | Should -BeExactly 'Refreshing the Purview portal session failed. Reconnect with Connect-PurviewPortal.'
                }
                elseif ($Writes) {
                    $failure.Exception.Message | Should -Match 'request was already attempted'
                    $failure.Exception.Message | Should -Not -Match 'run the command again'
                }
            }
            else {
                $failure | Should -BeNullOrEmpty
            }
            if ($Writes -and -not $ErrorId -and $AdminCommand -like 'New-*') {
                $state.GetVariable('fixtureReads') | Should -Be 1
                $state.GetVariable('fixtureReadUsedFirst') | Should -BeTrue
                $output.Count | Should -Be 1
                $output[0].Name | Should -Be 'synthetic-first'
            }
            else {
                $state.GetVariable('fixtureReads') | Should -Be ([int]$Reads)
                $output | Should -BeNullOrEmpty
            }
        }
        finally {
            $runner.Dispose()
            $runspace.Dispose()
        }
    }
}
