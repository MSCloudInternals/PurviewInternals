Describe 'Get-PurviewDeviceHealth count reporting' {
    BeforeEach {
        Mock Get-PurviewDeviceHealthPageHeader -ModuleName PurviewInternals { @{} }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { [pscustomobject]@{ Count = 2 } }
    }

    It 'preserves explicit zero, numeric strings, and the raw report' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            ConvertFrom-Json '{"count":0}'
        } -ParameterFilter { $Name -eq 'GetPurviewDeviceUpdatedCountLast1Day' }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            ConvertFrom-Json '{"Count":"5"}'
        } -ParameterFilter { $Name -eq 'GetPurviewDeviceCountLast30Day' }

        $report = Get-PurviewDeviceHealth -TenantId 'synthetic-tenant'
        $report.UpdatedLast1DayCount | Should -Be 0
        $report.UpdatedLast1DayCount | Should -BeOfType ([int])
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
}
