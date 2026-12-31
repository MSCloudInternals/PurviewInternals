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
            $Name -eq 'GetEDiscoveryCase' -and $RequireHttp200 -and $ValidateJsonMemberNames -and $PreserveJsonNames -and $TenantId -eq 'synthetic-tenant' -and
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

    It 'preserves a bare case object with optional metadata' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            ConvertFrom-Json '{"description":"Synthetic description","createdBy":null}'
        } -ParameterFilter { $Name -eq 'GetEDiscoveryCase' }

        $cases = @(Get-PurviewEDiscoveryCase)
        $cases | Should -HaveCount 1
        $cases[0].description | Should -BeExactly 'Synthetic description'
        $cases[0].PSObject.Properties.Name | Should -Contain 'createdBy'
        $cases[0].createdBy | Should -BeNullOrEmpty
    }

    It 'requires nonblank strings in the fields selected by each filter' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            ConvertFrom-Json @'
{
  "value": [
    {"displayName":"Synthetic case","status":"Active","id":"synthetic-id","description":"valid"},
    {"status":true,"id":true,"description":"missing name"},
    {"displayName":"  ","status":" ","id":" ","description":"blank strings"},
    {"displayName":42,"status":["Active"],"id":["synthetic-id"],"description":"wrong types"},
    {"displayName":"Second case","status":"Act*","id":"synthetic-id*","description":"literal match"}
  ]
}
'@
        } -ParameterFilter { $Name -eq 'GetEDiscoveryCase' }

        $all = @(Get-PurviewEDiscoveryCase)
        $all.description | Should -Be @('valid', 'missing name', 'blank strings', 'wrong types', 'literal match')
        $all[1].status | Should -BeOfType ([bool])
        @(Get-PurviewEDiscoveryCase -Name '*').description | Should -Be @('valid', 'literal match')
        @(Get-PurviewEDiscoveryCase -Status Active).description | Should -BeExactly 'valid'
        @(Get-PurviewEDiscoveryCase -Id 'SYNTHETIC-ID').description | Should -BeExactly 'valid'
        @(Get-PurviewEDiscoveryCase -Status 'Act*' -Id 'synthetic-id*').description | Should -BeExactly 'literal match'
    }

    It 'distinguishes <Shape> under Ignore without a caller try block' -ForEach @(
        @{ Shape = 'a terminal OData list'; Json = '{"@odata.count":0,"@odata.nextLink":null,"value":[]}'; Outcome = 'Empty' }
        @{ Shape = 'a continued OData list'; Json = '{"@odata.nextLink":"synthetic-case-response-canary","value":[{"id":"a"}]}'; Outcome = 'PurviewEDiscoveryCaseUnavailable' }
        @{ Shape = 'a malformed continuation'; Json = '{"@odata.nextLink":[],"value":[]}'; Outcome = 'PurviewEDiscoveryCaseUnavailable' }
        @{ Shape = 'a missing case'; Json = '{"@odata.count":2,"value":[{"id":"a"}]}'; Outcome = 'PurviewEDiscoveryCaseUnavailable' }
        @{ Shape = 'an understated count'; Json = '{"@odata.count":0,"value":[{"id":"a"}]}'; Outcome = 'PurviewEDiscoveryCaseUnavailable' }
        @{ Shape = 'a boolean count'; Json = '{"@odata.count":false,"value":[]}'; Outcome = 'PurviewEDiscoveryCaseUnavailable' }
        @{ Shape = 'an empty OData list'; Json = '{"value":[]}'; Outcome = 'Empty' }
        @{ Shape = 'an unrolled empty JSON list'; Json = '[]'; Outcome = 'Empty' }
        @{ Shape = 'an explicit OData error'; Json = '{"error":{"message":"synthetic-case-response-canary"},"value":[]}'; Outcome = 'PurviewEDiscoveryCaseUnavailable' }
        @{ Shape = 'an explicit failure status'; Json = '{"statusCode":403,"value":[]}'; Outcome = 'PurviewEDiscoveryCaseUnavailable' }
        @{ Shape = 'an unrelated bare object'; Json = '{"Unexpected":"synthetic-case-response-canary"}'; Outcome = 'PurviewEDiscoveryCaseUnavailable' }
        @{ Shape = 'a missing OData collection'; Json = '{"@odata.count":0}'; Outcome = 'PurviewEDiscoveryCaseUnavailable' }
        @{ Shape = 'a non-list OData collection'; Json = '{"value":{"displayName":"synthetic-case-response-canary"}}'; Outcome = 'PurviewEDiscoveryCaseUnavailable' }
        @{ Shape = 'a null OData collection'; Json = '{"value":null}'; Outcome = 'PurviewEDiscoveryCaseUnavailable' }
        @{ Shape = 'a partial list with an invalid item'; Json = '{"value":[{"displayName":"synthetic-case-response-canary"},null]}'; Outcome = 'PurviewEDiscoveryCaseUnavailable' }
        @{ Shape = 'a non-object list item'; Json = '[false]'; Outcome = 'PurviewEDiscoveryCaseUnavailable' }
        @{ Shape = 'an explicit null body'; Json = 'null'; Outcome = 'PurviewEDiscoveryCaseUnavailable' }
        @{ Shape = 'a helper failure'; Json = $null; Outcome = 'PurviewEDiscoveryCaseUnavailable' }
        @{ Shape = 'a disconnect'; Json = $null; Guard = 'Disconnect'; Outcome = 'PurviewPortalDisconnected' }
        @{ Shape = 'a replacement'; Json = $null; Guard = 'Replace'; Outcome = 'PurviewPortalConnectionChanged' }
    ) {
        $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
        $runner = [PowerShell]::Create()
        try {
            $null = $runner.AddScript({
                param($Manifest, $Json, $Guard)
                $global:caseFixtureContinued = $false
                $global:caseFixtureReads = 0
                $module = Import-Module $Manifest -PassThru -ErrorAction Stop
                & $module {
                    param($Json, $Guard)
                    $script:caseFixtureJson = $Json
                    $script:caseFixtureGuard = $Guard
                    function script:Get-PurviewPortalRequestHeader {
                        [CmdletBinding()]
                        param($TenantId, $RefererPath, $ClientPage)
                        @{}
                    }
                    function script:Invoke-PurviewRegisteredRoute {
                        [CmdletBinding()]
                        param($Name, $TenantId, $Headers, [switch]$PreserveJsonNames, [switch]$RequireHttp200, [switch]$ValidateJsonMemberNames)
                        $global:caseFixtureReads++
                        if ($Name -ne 'GetEDiscoveryCase') { throw 'Unexpected case fixture route.' }
                        if ($script:caseFixtureGuard -eq 'Disconnect') {
                            Assert-PurviewConnectionNotDisconnected -Epoch ([object]::new()) -AfterDispatch
                        }
                        if ($script:caseFixtureGuard -eq 'Replace') {
                            Assert-PurviewConnectionNotDisconnected -Epoch $script:purviewDisconnectEpoch -ConnectionRevision ([object]::new()) -AfterDispatch
                        }
                        if ($null -eq $script:caseFixtureJson) { throw 'synthetic-case-response-canary' }

                        # Match the existing proxy's JSON decoding and output enumeration.
                        $result = $script:caseFixtureJson | ConvertFrom-Json
                        return $result
                    }
                } $Json $Guard
                Get-PurviewEDiscoveryCase -ErrorAction Ignore
                $global:caseFixtureContinued = $true
            }).AddArgument($manifest).AddArgument($Json).AddArgument($Guard)

            $output = @()
            $failure = $null
            try { $output = @($runner.Invoke()) }
            catch [System.Management.Automation.MethodInvocationException] {
                $failure = $_.Exception.InnerException.ErrorRecord
            }
            $state = $runner.Runspace.SessionStateProxy
            $state.GetVariable('caseFixtureReads') | Should -Be 1
            $output.Count | Should -Be 0
            if ($Outcome -eq 'Empty') {
                $failure | Should -BeNullOrEmpty
                $state.GetVariable('caseFixtureContinued') | Should -BeTrue
            }
            else {
                $state.GetVariable('caseFixtureContinued') | Should -BeFalse
                ($failure.FullyQualifiedErrorId -split ',', 2)[0] | Should -BeExactly $Outcome
                $failure.TargetObject | Should -BeNullOrEmpty
                (@($failure; $runner.Streams.Error) | Out-String) | Should -Not -Match 'synthetic-case-response-canary'
                if ($Guard) {
                    $failure.Exception.Message | Should -Match 'Check the outcome before retrying'
                }
                else {
                    $failure.Exception.InnerException | Should -BeNullOrEmpty
                }
            }
        }
        finally {
            $runner.Dispose()
        }
    }
}
