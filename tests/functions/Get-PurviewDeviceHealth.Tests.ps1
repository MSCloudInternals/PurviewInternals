[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The test runner reads fixture state from its isolated runspace after the command terminates.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Headers', Justification = 'The offline route stub accepts the arguments sent by the cmdlet.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'TenantId', Justification = 'The offline route stub accepts the arguments sent by the cmdlet.')]
param()

Describe 'Get-PurviewDeviceHealth count reporting' {
    BeforeEach {
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{} } -ParameterFilter { $Page -eq 'DeviceHealth' }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { [pscustomobject]@{ Count = 2 } }
    }

    It 'preserves explicit zero, numeric strings, and the raw report' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            ConvertFrom-Json '{"count":0}'
        } -ParameterFilter { $Name -eq 'GetPurviewDeviceUpdatedCountLast1Day' }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            ConvertFrom-Json '{"Count":3.0}'
        } -ParameterFilter { $Name -eq 'GetPurviewDeviceCountLast7Day' }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            ConvertFrom-Json '{"Count":"5"}'
        } -ParameterFilter { $Name -eq 'GetPurviewDeviceCountLast30Day' }

        $report = Get-PurviewDeviceHealth -TenantId 'synthetic-tenant'
        $report.UpdatedLast1DayCount | Should -Be 0
        $report.UpdatedLast1DayCount | Should -BeOfType ([int])
        $report.Last7DayCount | Should -Be 3
        $report.Last30DayCount | Should -Be 5
        $report.Last30DayCount | Should -BeOfType ([int])
        $report.Raw.Last30Day.Count | Should -BeOfType ([string])
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 5 -ParameterFilter {
            $TenantId -eq 'synthetic-tenant'
        }
    }

    It 'stops the report when the three-day count is <Kind>' -ForEach @(
        @{ Kind = 'missing'; Json = '{"Status":"synthetic-response-marker"}' }
        @{ Kind = 'null'; Json = '{"Count":null}' }
        @{ Kind = 'fractional'; Json = '{"Count":1.5}' }
        @{ Kind = 'almost integral'; Json = '{"Count":1.0000000000000002}' }
        @{ Kind = 'a string with trailing NUL'; Json = '{"Count":"5\u0000"}' }
        @{ Kind = 'a string with a trailing control'; Json = '{"Count":"5\t"}' }
        @{ Kind = 'boolean'; Json = '{"Count":true}' }
        @{ Kind = 'negative'; Json = '{"Count":-1}' }
        @{ Kind = 'out of range'; Json = '{"Count":2147483648}' }
        @{ Kind = 'an array'; Json = '{"Count":[1]}' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ FixtureJson = $Json } {
            param($FixtureJson)
            $script:deviceHealthInvalidCountFixture = $FixtureJson
            Mock Invoke-PurviewRegisteredRoute {
                ConvertFrom-Json -InputObject $script:deviceHealthInvalidCountFixture
            } -ParameterFilter { $Name -eq 'GetPurviewDeviceCountLast3Day' }

            $output = [System.Collections.Generic.List[object]]::new()
            $failure = try {
                Get-PurviewDeviceHealth -ErrorAction Stop | ForEach-Object { $output.Add($_) }
            }
            catch { $_ }

            $failure.FullyQualifiedErrorId | Should -BeLike 'PurviewDeviceHealthInvalidCount*'
            $failure.Exception.Message | Should -Match 'Last3Day'
            $failure.Exception.Message | Should -Not -Match 'synthetic-response-marker'
            $output.Count | Should -Be 0
            Should -Invoke Invoke-PurviewRegisteredRoute -Exactly -Times 0 -ParameterFilter {
                $Name -in @('GetPurviewDeviceCountLast7Day', 'GetPurviewDeviceCountLast30Day')
            }
        }
    }

    It 'aborts after three reads with ErrorAction <Action> outside a caller try block' -ForEach @(
        @{ Action = 'Ignore' }
        @{ Action = 'SilentlyContinue' }
        @{ Action = 'Continue' }
    ) {
        $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
        $runner = [PowerShell]::Create()
        try {
            $null = $runner.AddScript({
                param($Manifest)
                $global:deviceHealthFixtureSends = [System.Collections.Generic.List[string]]::new()
                $global:deviceHealthFixtureContinued = $false
                $module = Import-Module $Manifest -PassThru -ErrorAction Stop
                & $module {
                    function script:Get-PurviewPageHeader { @{} }
                    function script:Invoke-PurviewRegisteredRoute {
                        param($Name, $Headers, $TenantId)
                        $global:deviceHealthFixtureSends.Add($Name)
                        if ($Name -eq 'GetPurviewDeviceCountLast3Day') {
                            return [pscustomobject]@{ Status = 'synthetic-raw-health-canary' }
                        }
                        return [pscustomobject]@{ Count = 2 }
                    }
                }
            }).AddArgument($manifest)
            $runner.Invoke() | Out-Null
            $runner.HadErrors | Should -BeFalse
            $runner.Commands.Clear()

            $null = $runner.AddScript({
                param($Action)
                Get-PurviewDeviceHealth -ErrorAction $Action
                $global:deviceHealthFixtureContinued = $true
            }).AddArgument($Action)

            $output = @()
            $failure = $null
            try { $output = @($runner.Invoke()) }
            catch [System.Management.Automation.MethodInvocationException] {
                $failure = $_.Exception.InnerException.ErrorRecord
            }

            $state = $runner.Runspace.SessionStateProxy
            $output | Should -BeNullOrEmpty
            ($state.GetVariable('deviceHealthFixtureSends') -join ',') | Should -BeExactly (
                'GetPurviewDeviceUpdatedCountLast1Day,GetPurviewDeviceCountLast1Day,GetPurviewDeviceCountLast3Day'
            )
            $state.GetVariable('deviceHealthFixtureContinued') | Should -BeFalse
            $failure.FullyQualifiedErrorId | Should -BeLike 'PurviewDeviceHealthInvalidCount*'
            $failure.Exception.Message | Should -Match 'Last3Day'
            $failure.TargetObject | Should -BeNullOrEmpty
            (@($failure; $runner.Streams.Error; $state.GetVariable('Error')) | Out-String) |
                Should -Not -Match 'synthetic-raw-health-canary'
        }
        finally {
            $runner.Dispose()
        }
    }
}
