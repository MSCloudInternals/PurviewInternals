Describe 'Get-PurviewDevice page repeats' {
    BeforeEach {
        Mock Get-PurviewDevicePageHeader -ModuleName PurviewInternals { @{} }
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals { $null }
    }

    It 'stops on a reordered mixed-ID page with the same full rows' {
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            '[{"SenseMachineId":"machine-a","ComputerDnsName":"known"},{"ComputerDnsName":"unknown","Details":{"Build":[{},[],null,1],"Revision":2}}]' |
                ConvertFrom-Json
        } -ParameterFilter { $Path -like '*pageIndex=1' }
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            '[{"Details":{"Revision":2,"Build":[{},[],null,1]},"ComputerDnsName":"unknown"},{"ComputerDnsName":"known","SenseMachineId":"machine-a"}]' |
                ConvertFrom-Json
        } -ParameterFilter { $Path -like '*pageIndex=2' }

        $devices = @(Get-PurviewDevice -MaxPages 3 -WarningVariable warnings -WarningAction SilentlyContinue)
        $devices.Name | Should -Be @('known', 'unknown')
        ($warnings -join ' ') | Should -Match 'repeated a page at index 2'
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Exactly -Times 2
    }

    It 'retains distinct full rows sharing a DNS name and missing an ID' {
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ ComputerDnsName = 'shared'; Details = [pscustomobject]@{ Build = 'A' } }
        } -ParameterFilter { $Path -like '*pageIndex=1' }
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ ComputerDnsName = 'shared'; Details = [pscustomobject]@{ Build = 'a' } }
        } -ParameterFilter { $Path -like '*pageIndex=2' }

        $devices = @(Get-PurviewDevice -MaxPages 3 -WarningVariable warnings)
        $devices.Name | Should -Be @('shared', 'shared')
        $devices[0].Raw.Details.Build | Should -BeExactly 'A'
        $devices[1].Raw.Details.Build | Should -BeExactly 'a'
        $warnings | Should -BeNullOrEmpty
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Exactly -Times 3
    }

    It 'keeps nested array order and distinguishes empty arrays from arrays containing null' {
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            $content = switch -Wildcard ($Path) {
                '*pageIndex=1' { '{"ComputerDnsName":"shared","Details":[[],null]}' }
                '*pageIndex=2' { '{"ComputerDnsName":"shared","Details":[[null],null]}' }
                '*pageIndex=3' { '{"ComputerDnsName":"shared","Details":[null,[]]}' }
            }
            $content | ConvertFrom-Json
        } -ParameterFilter { $Path -match 'pageIndex=[123]$' }

        @(Get-PurviewDevice -MaxPages 4).Count | Should -Be 3
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Exactly -Times 4
    }

    It 'still stops on the same complete IDs even when row contents change' {
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ ComputerDnsName = 'first'; SenseMachineId = 'machine-a' }
            [pscustomobject]@{ ComputerDnsName = 'second'; SenseMachineId = 'machine-b' }
        } -ParameterFilter { $Path -like '*pageIndex=1' }
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ ComputerDnsName = 'changed'; SenseMachineId = 'MACHINE-B' }
            [pscustomobject]@{ ComputerDnsName = 'changed'; SenseMachineId = 'MACHINE-A' }
        } -ParameterFilter { $Path -like '*pageIndex=2' }

        $devices = @(Get-PurviewDevice -MaxPages 3 -WarningAction SilentlyContinue)
        $devices.Name | Should -Be @('first', 'second')
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Exactly -Times 2
    }
}
