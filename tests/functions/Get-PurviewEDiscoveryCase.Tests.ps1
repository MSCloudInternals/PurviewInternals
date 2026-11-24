Describe 'Get-PurviewEDiscoveryCase inspection' {
    BeforeEach {
        Mock Get-PurviewPortalRequestHeader -ModuleName PurviewInternals { @{ 'x-clientpage' = '/settings/application-settings/ediscovery' } }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { throw 'Unexpected eDiscovery request.' }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            $fixture = ConvertFrom-Json @'
{
  "@odata.count": 3,
  "value": [
    {
      "id": "11111111-1111-4111-8111-111111111111",
      "displayName": "Synthetic matter Alpha",
      "status": "Active",
      "caseType": "AdvancedEdiscovery",
      "description": "Original synthetic metadata"
    },
    {
      "id": "22222222-2222-4222-8222-222222222222",
      "displayName": "Synthetic matter Beta",
      "status": "Closed"
    },
    {
      "id": "33333333-3333-4333-8333-333333333333",
      "displayName": "Other synthetic case",
      "status": "Active"
    }
  ]
}
'@
            if ($TenantId -eq 'synthetic-bare') {
                return $fixture.value
            }
            return $fixture
        } -ParameterFilter { $Name -eq 'GetEDiscoveryCase' }
    }

    It 'preserves the unfiltered records, order, and positional tenant argument' {
        $cases = @(Get-PurviewEDiscoveryCase 'synthetic-tenant')
        $cases | Should -HaveCount 3
        $cases[0].description | Should -BeExactly 'Original synthetic metadata'
        $cases[1].status | Should -BeExactly 'Closed'
        $cases[2].displayName | Should -BeExactly 'Other synthetic case'
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times 1 -Exactly
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            $Name -eq 'GetEDiscoveryCase' -and $TenantId -eq 'synthetic-tenant' -and
            $Headers['x-clientpage'] -eq '/settings/application-settings/ediscovery'
        }
    }

    It 'combines the case display-name pattern and lifecycle status in one list read' {
        $cases = @(Get-PurviewEDiscoveryCase -Name 'Synthetic matter*' -Status active -TenantId 'synthetic-tenant')
        $cases | Should -HaveCount 1
        $cases[0].id | Should -BeExactly '11111111-1111-4111-8111-111111111111'
        $cases[0].caseType | Should -BeExactly 'AdvancedEdiscovery'
        $cases[0].description | Should -BeExactly 'Original synthetic metadata'
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times 1 -Exactly
    }

    It 'matches case IDs exactly on the existing list route, including the bare collection shape' {
        $cases = @(Get-PurviewEDiscoveryCase -TenantId 'synthetic-bare' -Id '22222222-2222-4222-8222-222222222222')
        $cases | Should -HaveCount 1
        $cases[0].displayName | Should -BeExactly 'Synthetic matter Beta'
        @(Get-PurviewEDiscoveryCase -Id '22222222*') | Should -HaveCount 0
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times 2 -Exactly
    }

    It 'returns no cases from an empty list or when nothing matches' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{ value = @() }
        } -ParameterFilter { $Name -eq 'GetEDiscoveryCase' -and $TenantId -eq 'synthetic-empty' }

        @(Get-PurviewEDiscoveryCase -Status Active -TenantId 'synthetic-empty') | Should -HaveCount 0
        @(Get-PurviewEDiscoveryCase -Status 'Archived') | Should -HaveCount 0
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times 2 -Exactly
    }
}
