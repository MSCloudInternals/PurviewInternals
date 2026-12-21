Describe 'Get-PurviewEndpointDlpMachineStatusHistory proxy dispatch' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:previousHistoryTestSession = $script:purviewPortalSession
            $script:previousHistoryTestConnection = $script:purviewPortalConnection
            $script:purviewPortalConnection = [pscustomobject]@{ TenantId = 'connected-tenant' }
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession.Cookies.Add(
                [System.Net.Cookie]::new('XSRF-TOKEN', 'synthetic', '/', 'purview.microsoft.com')
            )
        }
        Mock Test-PurviewConnectionRefreshRequired -ModuleName PurviewInternals { $false }
        Mock Invoke-WebRequest -ModuleName PurviewInternals { throw 'Unexpected history request.' }
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:previousHistoryTestSession
            $script:purviewPortalConnection = $script:previousHistoryTestConnection
            Remove-Variable previousHistoryTestSession, previousHistoryTestConnection -Scope Script
        }
    }

    It 'reads ordered buckets through the real proxy with both bounds and the tenant override' {
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            [pscustomobject]@{
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '[{"TimeLabel":"2026-10-29T00:00:00Z","TotalCount":2147483648},{"TimeLabel":"Oct 30","TotalCount":0}]'
            }
        } -ParameterFilter {
            $Method -eq 'Get' -and $null -eq $Body -and
            $Uri -ceq 'https://purview.microsoft.com/apiproxy/edlp/dlpInternalApi/api/cloud/dlp/machines/summaryStatus?lookingBackInDays=7&lastPolicyUpdateTime=2026-10-29T13%3A02%3A03.0000000%2B05%3A30' -and
            $Headers['tenantid'] -eq 'synthetic-tenant' -and $Headers['x-tid'] -eq 'synthetic-tenant' -and
            $Headers['x-clientpage'] -eq 'reportdeviceshealth@mip'
        }

        $history = @(Get-PurviewEndpointDlpMachineStatusHistory -LookingBackInDays 7 -LastPolicyUpdateTime '2026-10-29T13:02:03+05:30' -TenantId 'synthetic-tenant')
        $history | Should -HaveCount 2
        $history[0].TimeLabel | Should -BeExactly '2026-10-29T00:00:00Z'
        $history[0].TimeLabel | Should -BeOfType ([string])
        $history[0].TotalCount | Should -Be 2147483648
        $history[0].TotalCount | Should -BeOfType ([long])
        $history[1].TimeLabel | Should -BeExactly 'Oct 30'
        $history[1].TotalCount | Should -Be 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'rejects a missing cutoff before preparing or dispatching a request' {
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { throw 'Unexpected header preparation.' } -ParameterFilter { $Page -eq 'DeviceHealth' }

        { Get-PurviewEndpointDlpMachineStatusHistory -LookingBackInDays 7 } |
            Should -Throw '*Specify -LastPolicyUpdateTime*' -ErrorId 'PurviewEndpointDlpMachineStatusHistoryMissingCutoff,Get-PurviewEndpointDlpMachineStatusHistory'
        Should -Invoke Get-PurviewPageHeader -ModuleName PurviewInternals -Exactly -Times 0 -ParameterFilter { $Page -eq 'DeviceHealth' }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'omits an unsupplied lookback and emits no records for an empty array' {
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ Headers = @{ 'Content-Type' = 'application/json' }; Content = '[]' }
        } -ParameterFilter { $Method -eq 'Get' }

        @(Get-PurviewEndpointDlpMachineStatusHistory -LastPolicyUpdateTime '2026-10-29T00:00:00Z') | Should -HaveCount 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Uri -ceq 'https://purview.microsoft.com/apiproxy/edlp/dlpInternalApi/api/cloud/dlp/machines/summaryStatus?lastPolicyUpdateTime=2026-10-29T00%3A00%3A00.0000000%2B00%3A00' -and
            $Headers['tenantid'] -eq 'connected-tenant' -and $Headers['x-tid'] -eq 'connected-tenant'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'keeps a singleton bucket with an integer beyond Int64' {
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            [pscustomobject]@{
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '[{"TimeLabel":"Oct 30","TotalCount":9223372036854775808}]'
            }
        } -ParameterFilter { $Method -eq 'Get' }

        $history = @(Get-PurviewEndpointDlpMachineStatusHistory -LastPolicyUpdateTime '2026-10-29T00:00:00Z')
        $history | Should -HaveCount 1
        $history[0].TotalCount | Should -BeOfType ([System.Numerics.BigInteger])
        $history[0].TotalCount | Should -Be ([System.Numerics.BigInteger]::Parse('9223372036854775808'))
    }

    It 'rejects <Case> without a fallback request or partial result' -ForEach @(
        @{ Case = 'an object in place of an array'; Json = '{"TimeLabel":"Oct 30","TotalCount":4}'; ErrorText = '*unexpected response shape*' }
        @{ Case = 'a null entry'; Json = '[null]'; ErrorText = '*invalid time bucket*' }
        @{ Case = 'a fractional count after a valid bucket'; Json = '[{"TimeLabel":"Oct 30","TotalCount":4},{"TimeLabel":"Oct 31","TotalCount":1.5}]'; ErrorText = '*invalid time bucket*' }
        @{ Case = 'a lowercase TimeLabel key after a valid bucket'; Json = '[{"TimeLabel":"Oct 30","TotalCount":4},{"timelabel":"Oct 31","TotalCount":5}]'; ErrorText = '*invalid time bucket*' }
        @{ Case = 'a lowercase TotalCount key after a valid bucket'; Json = '[{"TimeLabel":"Oct 30","TotalCount":4},{"TimeLabel":"Oct 31","totalcount":5}]'; ErrorText = '*invalid time bucket*' }
        @{ Case = 'a missing count'; Json = '[{"TimeLabel":"Oct 30"}]'; ErrorText = '*invalid time bucket*' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ FixtureJson = $Json; ExpectedError = $ErrorText } {
            param($FixtureJson, $ExpectedError)
            $fixtureResponse = [pscustomobject]@{
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = $FixtureJson
            }
            Mock Invoke-WebRequest { $fixtureResponse }
            $emitted = [System.Collections.Generic.List[object]]::new()
            { Get-PurviewEndpointDlpMachineStatusHistory -LastPolicyUpdateTime '2026-10-29T00:00:00Z' | ForEach-Object { $emitted.Add($_) } } |
                Should -Throw $ExpectedError
            $emitted | Should -HaveCount 0
            Should -Invoke Invoke-WebRequest -Exactly -Times 1
        }
    }
}
