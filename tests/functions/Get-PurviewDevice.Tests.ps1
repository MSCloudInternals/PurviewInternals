Describe 'Get-PurviewDevice paging' {
    BeforeEach {
        Mock Get-PurviewDevicePageHeader -ModuleName PurviewInternals { @{} }
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals { throw 'Unexpected device page request.' }
    }

    It 'matches the portal with one request at page index 1 by default' {
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            @([pscustomobject]@{
                ComputerDnsName = 'device-first'
                LastSeen = '2026-05-30T03:24:22Z'
                IsDlpEnabled = $false
            })
        } -ParameterFilter { $Method -eq 'Get' -and $Path -eq '/mtp/ndr/dlpmachines?lookingBackInDays=30&pageSize=50&pageIndex=1' }

        $devices = @(Get-PurviewDevice)
        $devices | Should -HaveCount 1
        $devices[0].Name | Should -Be 'device-first'
        $devices[0].LastSeen | Should -BeOfType ([datetime])
        $devices[0].IsDlpEnabled | Should -BeOfType ([bool])
        $devices[0].IsDlpEnabled | Should -BeFalse
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'starts at explicit index 0 and filters later pages including a value envelope' {
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            @([pscustomobject]@{ ComputerDnsName = 'device-other' })
        } -ParameterFilter { $Path -like '*pageSize=2&pageIndex=0' }
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ value = @([pscustomobject]@{ ComputerDnsName = 'device-match'; HealthStatus = 'Active' }) }
        } -ParameterFilter { $Path -like '*pageSize=2&pageIndex=1' }
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ value = @() }
        } -ParameterFilter { $Path -like '*pageSize=2&pageIndex=2' }

        $devices = @(Get-PurviewDevice -PageIndex 0 -PageSize 2 -MaxPages 4 -ActiveOnly -Name '*match')
        $devices | Should -HaveCount 1
        $devices[0].Name | Should -Be 'device-match'
        $devices[0].Raw.ComputerDnsName | Should -Be 'device-match'
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Exactly -Times 3
    }

    It 'preserves an explicit starting index and obeys the page cap' {
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ SenseMachineId = 'machine-4' }
        } -ParameterFilter { $Path -like '*pageIndex=4' }
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ SenseMachineId = 'machine-5' }
        } -ParameterFilter { $Path -like '*pageIndex=5' }

        $devices = @(Get-PurviewDevice -PageIndex 4 -MaxPages 2)
        $devices.SenseMachineId | Should -Be @('machine-4', 'machine-5')
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Exactly -Times 2
    }

    It 'stops before emitting a repeated page even when device order changes' {
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ SenseMachineId = 'machine-a' }
            [pscustomobject]@{ SenseMachineId = 'machine-b' }
        } -ParameterFilter { $Path -like '*pageIndex=1' }
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ SenseMachineId = 'machine-b' }
            [pscustomobject]@{ SenseMachineId = 'machine-a' }
        } -ParameterFilter { $Path -like '*pageIndex=2' }

        $devices = @(Get-PurviewDevice -MaxPages 5 -WarningVariable inventoryWarnings -WarningAction SilentlyContinue)
        $devices | Should -HaveCount 2
        ($inventoryWarnings -join ' ') | Should -Match 'repeated a page at index 2'
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Exactly -Times 2
    }

    It 'returns zero devices for an empty transport response' {
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals { $null }
        @(Get-PurviewDevice -MaxPages 5) | Should -HaveCount 0
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'reports an unknown envelope without printing its content' {
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals { [pscustomobject]@{ unexpected = 'synthetic-content' } }
        $failure = { Get-PurviewDevice } | Should -Throw '*unrecognized response on page 1*' -PassThru
        $failure.Exception.Message | Should -Not -Match 'synthetic-content'
    }

    It 'rejects a requested range that would overflow the page index' {
        { Get-PurviewDevice -PageIndex ([int]::MaxValue) -MaxPages 2 } | Should -Throw '*exceeds the maximum page index*'
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'retrieves through short pages and filters only after the terminal page' {
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ value = @([pscustomobject]@{ SenseMachineId = 'a'; HasDlpACBandwidthExceeded = $false }) }
        } -ParameterFilter { $Path -like '*pageIndex=0' }
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ SenseMachineId = 'b'; HasDlpACBandwidthExceeded = $true; DefenderMoCampVersion = '1.2.3' }
        } -ParameterFilter { $Path -like '*pageIndex=1' }
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ value = @() }
        } -ParameterFilter { $Path -like '*pageIndex=2' }

        $devices = @(Get-PurviewDevice -All -PageIndex 0 -PageSize 50 -BandwidthExceededOnly)
        $devices | Should -HaveCount 1
        $devices[0].SenseMachineId | Should -Be 'b'
        $devices[0].HasDlpACBandwidthExceeded | Should -BeTrue
        $devices[0].DefenderMoCampVersion | Should -Be '1.2.3'
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Exactly -Times 3
    }

    It 'preserves an unknown bandwidth flag as null' {
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ SenseMachineId = 'a' }
        }
        $device = Get-PurviewDevice
        $device.HasDlpACBandwidthExceeded | Should -BeNullOrEmpty
        $device.DefenderMoCampVersion | Should -BeNullOrEmpty
    }

    It 'rejects conflicting paging options before requesting a page' {
        { Get-PurviewDevice -All -MaxPages 2 } | Should -Throw '*cannot be combined*'
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'rejects duplicate or missing machine IDs without outputting partial results' -ForEach @(
        @{ Scenario = 'duplicate'; SecondPage = [pscustomobject]@{ SenseMachineId = 'a' }; Message = '*repeated machine*' }
        @{ Scenario = 'missing'; SecondPage = [pscustomobject]@{ ComputerDnsName = 'missing-id' }; Message = '*no SenseMachineId*' }
    ) {
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ SenseMachineId = 'a' }
        } -ParameterFilter { $Path -like '*pageIndex=1' }
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals { $SecondPage } -ParameterFilter { $Path -like '*pageIndex=2' }

        $partial = @()
        { Get-PurviewDevice -All | ForEach-Object { $partial += $_ } } | Should -Throw $Message
        $partial | Should -HaveCount 0
    }

    It 'rejects overflow on an all-page scan without outputting partial results' {
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ SenseMachineId = 'a' }
        }
        $partial = @()
        { Get-PurviewDevice -All -PageIndex ([int]::MaxValue) | ForEach-Object { $partial += $_ } } |
            Should -Throw '*exceeded the supported PageIndex range*'
        $partial | Should -HaveCount 0
    }

    It 'propagates a later device-page failure without outputting partial results' {
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ SenseMachineId = 'a' }
        } -ParameterFilter { $Path -like '*pageIndex=1' }
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            throw 'The next device page failed.'
        } -ParameterFilter { $Path -like '*pageIndex=2' }

        $partial = @()
        { Get-PurviewDevice -All | ForEach-Object { $partial += $_ } } | Should -Throw '*next device page failed*'
        $partial | Should -HaveCount 0
    }
}
