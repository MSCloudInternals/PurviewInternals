[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester consumes the discovery variables as test data.')]
param()

Describe 'App retention, hold policy, and eDiscovery administrator writes' {
    BeforeDiscovery {
        $resources = @(
            @{
                Resource = 'AppRetentionPolicy'; Remote = 'AppRetentionCompliancePolicy'; IdField = 'PolicyId'
                Fields = @{ Comment = ''; Enabled = $false; Applications = @('AppOne', 'AppTwo') }
                CreateFields = @{}; Page = 'datalifecyclemanagementretentionpolicies@mip'
                Route = '/datalifecyclemanagement/microsoft365/retentionpolicies'
            }
            @{
                Resource = 'AppRetentionRule'; Remote = 'AppRetentionComplianceRule'; IdField = 'RuleId'
                Fields = @{ Comment = ''; RetentionDuration = 0; RetentionComplianceAction = 'Keep'; Disabled = $false }
                CreateFields = @{ Policy = 'Owner' }; Page = 'datalifecyclemanagementretentionpolicies@mip'
                Route = '/datalifecyclemanagement/microsoft365/retentionpolicies'
            }
            @{
                Resource = 'HoldCompliancePolicy'; Remote = 'HoldCompliancePolicy'; IdField = 'PolicyId'
                Fields = @{
                    Comment = ''; Enabled = $false; ExchangeLocation = @('mail@example.test')
                    SharePointLocation = @('https://example.test/site'); ModernGroupLocation = @()
                }
                CreateFields = @{}; Page = 'ediscovery@scc'; Route = '/ediscovery'
            }
        )
        $operations = @(
            foreach ($resource in $resources) {
                foreach ($verb in 'New', 'Set', 'Remove') {
                    $resource + @{ Command = "${verb}-Purview$($resource.Resource)"; Backend = "${verb}-$($resource.Remote)"; Verb = $verb }
                }
            }
            @{
                Command = 'Update-PurviewEDiscoveryCaseAdmin'; Backend = 'Update-eDiscoveryCaseAdmin'; Verb = 'Update'
                Page = 'ediscovery@scc'; Route = '/ediscovery'
            }
        )
        $targeted = $operations.Where({ $_.Verb -in 'Set', 'Remove' })
        $updates = $operations.Where({ $_.Verb -eq 'Set' })
        $readbacks = $operations.Where({ $_.Verb -in 'New', 'Set' })
        $extraParameters = $operations.Where({ $_.Verb -ne 'Remove' })
    }

    BeforeEach {
        InModuleScope PurviewInternals {
            $script:wave9aConnection = @{
                Session = $script:purviewPortalSession
                Connection = $script:purviewPortalConnection
                Headers = $script:purviewPortalHeaders
                Epoch = $script:purviewDisconnectEpoch
                Revision = $script:purviewConnectionRevision
            }
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'fake%3Atoken', '/', 'purview.microsoft.com'))
            $script:purviewPortalConnection = [pscustomobject]@{ TenantId = 'active-tenant' }
            $script:purviewPortalHeaders = @{}
            $script:purviewDisconnectEpoch = [object]::new()
            $script:purviewConnectionRevision = [object]::new()
        }
        Mock Test-PurviewConnectionRefreshRequired { $false } -ModuleName PurviewInternals
        Mock Start-Sleep {} -ModuleName PurviewInternals
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
        } -ModuleName PurviewInternals
        $writeArgs = switch ($Verb) {
            'New' { $Fields + $CreateFields + @{ Name = 'Pilot' } }
            'Set' { $Fields + @{ Identity = 'Pilot' } }
            'Remove' { @{ Identity = 'Pilot' } }
            'Update' { @{ Users = @(' first@example.test ', 'second@example.test') } }
        }
        $assignedId = 'afacfaa2-31f5-425e-bc8e-f91e1bfde510'
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:wave9aConnection.Session
            $script:purviewPortalConnection = $script:wave9aConnection.Connection
            $script:purviewPortalHeaders = $script:wave9aConnection.Headers
            $script:purviewDisconnectEpoch = $script:wave9aConnection.Epoch
            $script:purviewConnectionRevision = $script:wave9aConnection.Revision
            Remove-Variable wave9aConnection -Scope Script
        }
    }

    It '<Command> sends the exact Ucc wire contract' -ForEach $operations {
        $expected = $writeArgs.Clone()
        if ($Verb -ne 'Remove') {
            $writeArgs.AdditionalParameters = @{ Keys = 'extra'; OtherOption = @{ Enabled = $false } }
            $expected += $writeArgs.AdditionalParameters
        }
        if ($Verb -eq 'Update') {
            $expected.Users = @('first@example.test', 'second@example.test')
        }
        if ($Verb -in 'Remove', 'Update') {
            $expected.Confirm = $false
        }

        @(& $Command @writeArgs -TenantId 'target-tenant' -Confirm:$false).Count | Should -Be 0

        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $inputContract = (ConvertFrom-Json $Body -AsHashtable).CmdletInput
            $inputContract.CmdletName | Should -BeExactly $Backend
            $inputContract.Parameters.psbase.Count | Should -Be $expected.psbase.Count
            foreach ($key in $expected.psbase.Keys) {
                $inputContract.Parameters.Contains($key) | Should -BeTrue
                (ConvertTo-Json -InputObject $inputContract.Parameters[$key] -Compress) |
                    Should -BeExactly (ConvertTo-Json -InputObject $expected[$key] -Compress)
            }
            $Method -eq 'Post' -and
            $Uri -eq 'https://purview.microsoft.com/apiproxy/admin/Beta/target-tenant/InvokeCommand' -and
            $Headers['x-tid'] -eq 'target-tenant' -and $Headers['x-servicetype'] -eq 'Ucc' -and
            $Headers['x-clientpkgversion'] -eq '1.1.722.14' -and $Headers['x-clientpage'] -eq $Page -and
            $Headers.Referer -eq "https://purview.microsoft.com$Route"
        }
    }

    It '<Command> previews with zero HTTP calls' -ForEach $operations {
        if ($Verb -ne 'Remove') {
            $writeArgs.PassThru = $true
        }
        @(& $Command @writeArgs -TenantId 'target-tenant' -WhatIf).Count | Should -Be 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> rejects reserved fields even when they shadow Keys' -ForEach $extraParameters {
        $reserved = switch ($Verb) {
            'New' { 'Comment' }
            'Set' { 'Comment'; if ($Resource -eq 'AppRetentionRule') { 'Policy' } }
            'Update' { 'uSeRs' }
        }
        foreach ($key in @('Confirm', 'TenantId', 'Identity', 'AdditionalHeaders') + $reserved) {
            { & $Command @writeArgs -AdditionalParameters @{ Keys = 'shadow'; $key = 'blocked' } -Confirm:$false } |
                Should -Throw '*reserved parameter*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> requires at least one update' -ForEach $updates {
        { & $Command -Identity 'Pilot' -PassThru -AdditionalParameters @{} -Confirm:$false } | Should -Throw '*at least one update parameter*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> accepts a getter record, scalar identity, and unambiguous dictionary envelope' -ForEach $targeted {
        $record = @{ Name = 'Pilot'; Identity = 'Display identity'; $IdField = $assignedId; Keys = 'shadow' }
        $readResponse = @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }
            Content = ConvertTo-Json -InputObject @{ ResultData = @($record) } -Compress
        }
        Mock Invoke-WebRequest { $readResponse } -ModuleName PurviewInternals -ParameterFilter {
            $Method -eq 'Get' -or ($Body -and (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq "Get-$Remote")
        }
        $updateArgs = if ($Verb -eq 'Set') { $Fields.Clone() } else { @{} }
        & "Get-Purview$Resource" -TenantId 'target-tenant' | & $Command @updateArgs -TenantId 'target-tenant' -Confirm:$false
        'Direct identity' | & $Command @updateArgs -Confirm:$false
        & $Command @updateArgs -InputObject @{ Keys = 'shadow'; ResultData = @($record) } -Confirm:$false

        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter {
            if ($Body) {
                $sent = (ConvertFrom-Json $Body).CmdletInput
                $sent.CmdletName -eq $Backend -and $sent.Parameters.Identity -eq $assignedId
            }
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            if ($Body) {
                $sent = (ConvertFrom-Json $Body).CmdletInput
                $sent.CmdletName -eq $Backend -and $sent.Parameters.Identity -eq 'Direct identity'
            }
        }
    }

    It '<Command> rejects ambiguous or malformed input before dispatch' -ForEach $targeted {
        $updateArgs = if ($Verb -eq 'Set') { $Fields.Clone() } else { @{} }
        $envelope = @{ Value = @(@{ Name = 'Pilot' }); $IdField = $null; Keys = 'shadow' }
        { & $Command @updateArgs -InputObject $envelope -Confirm:$false } | Should -Throw '*Ambiguous*'
        $malformed = @{ ResultData = @(@{ Name = 'Pilot' }, @{ Other = 'unknown' }) }
        { & $Command @updateArgs -InputObject $malformed -Confirm:$false } | Should -Throw '*without an identity*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> stops after active tenant drift with an explicit tenant override' -ForEach $operations {
        Mock Invoke-WebRequest {
            & (Get-Module PurviewInternals) { $script:purviewPortalConnection.TenantId = 'different-active-tenant' }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
        } -ModuleName PurviewInternals
        if ($Verb -ne 'Remove') {
            $writeArgs.PassThru = $true
        }
        { & $Command @writeArgs -TenantId 'target-tenant' -Confirm:$false } | Should -Throw '*connection changed*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It '<Command> redacts nested Admin API errors' -ForEach $operations {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"ResultData":"[{\"value\":[{\"ErrorData\":{\"ErrorMessage\":\"private-tenant-marker\"}}]}]"}'
            }
        } -ModuleName PurviewInternals
        $failure = { & $Command @writeArgs -Confirm:$false } | Should -Throw "*$Backend*failed*" -PassThru
        ($failure | Out-String) | Should -Not -Match 'private-tenant-marker'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It '<Command> reads back the verified record through its getter' -ForEach $readbacks {
        $getter = "Get-Purview$Resource"
        Mock $getter {
            [pscustomobject]@{ Name = 'Pilot'; $IdField = $assignedId; Policy = 'Owner' }
        } -ModuleName PurviewInternals
        (& $Command @writeArgs -TenantId 'target-tenant' -PassThru -Confirm:$false).$IdField | Should -Be $assignedId
        if ($Resource -eq 'AppRetentionRule' -and $Verb -eq 'New') {
            Should -Invoke $getter -Exactly -Times 1 -ModuleName PurviewInternals -ParameterFilter {
                $Policy -eq 'Owner' -and $TenantId -eq 'target-tenant'
            }
        }
        else {
            Should -Invoke $getter -Exactly -Times 1 -ModuleName PurviewInternals -ParameterFilter {
                $TenantId -eq 'target-tenant' -and $Raw
            }
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It '<Command> bounds lookup retries and rejects conflicting assigned IDs' -ForEach $readbacks {
        $getter = "Get-Purview$Resource"
        $ack = @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }
            Content = ConvertTo-Json -InputObject @{ value = @(@{ Name = 'Pilot'; $IdField = $assignedId }) } -Compress
        }
        Mock Invoke-WebRequest { $ack } -ModuleName PurviewInternals
        Mock $getter {
            @{ value = @(@{ Name = 'Pilot'; $IdField = 'conflicting-id'; Policy = 'Owner' }) }
        } -ModuleName PurviewInternals
        { & $Command @writeArgs -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke $getter -ModuleName PurviewInternals -Exactly -Times 3
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Exactly -Times 2
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It '<Command> rejects a write acknowledgement for a different name' -ForEach $readbacks {
        $getter = "Get-Purview$Resource"
        Mock $getter {} -ModuleName PurviewInternals
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[{"Name":"Other"}]}' }
        } -ModuleName PurviewInternals
        { & $Command @writeArgs -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke $getter -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'rejects wrong or conflicting ownership during app rule creation and pipeline updates' {
        Mock Get-PurviewAppRetentionRule {
            @{ value = @(@{ Name = 'Pilot'; RuleId = $assignedId; Policy = 'Owner'; PolicyName = 'Wrong' }) }
        } -ModuleName PurviewInternals
        { New-PurviewAppRetentionRule -Name Pilot -Policy Owner -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        { @{ Name = 'Pilot'; RuleId = $assignedId; Policy = 'Owner' } | Set-PurviewAppRetentionRule -Comment 'Updated' -PassThru -Confirm:$false } |
            Should -Throw '*could not confirm a unique record*'
        Should -Invoke Get-PurviewAppRetentionRule -ModuleName PurviewInternals -Exactly -Times 6
    }

    It 'rejects duplicate matches during create readback' {
        Mock Get-PurviewHoldCompliancePolicy {
            @{ value = @(@{ Name = 'Pilot'; PolicyId = 'first' }, @{ Name = 'Pilot'; PolicyId = 'second' }) }
        } -ModuleName PurviewInternals
        { New-PurviewHoldCompliancePolicy -Name Pilot -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Get-PurviewHoldCompliancePolicy -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'validates every administrator user before dispatch' {
        { Update-PurviewEDiscoveryCaseAdmin -Users @() -Confirm:$false } | Should -Throw
        { Update-PurviewEDiscoveryCaseAdmin -Users @('first@example.test', '') -Confirm:$false } | Should -Throw
        { Update-PurviewEDiscoveryCaseAdmin -Users @('first@example.test', '   ') -Confirm:$false } | Should -Throw '*nonblank*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'returns the complete replacement administrator list through the getter' {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"value":[{"Identity":"second@example.test"},{"UserPrincipalName":"FIRST@example.test","Identity":"first@example.test"}]}'
            }
        } -ModuleName PurviewInternals -ParameterFilter {
            $Body -and (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq 'Get-eDiscoveryCaseAdmin'
        }
        $records = @(Update-PurviewEDiscoveryCaseAdmin -Users ' first@example.test ', 'second@example.test' -TenantId 'target-tenant' -PassThru -Confirm:$false)
        $records.Identity | Should -Be @('second@example.test', 'first@example.test')
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter {
            $Headers['x-tid'] -eq 'target-tenant'
        }
    }

    It 'rejects a stale or ambiguous administrator list after three reads' {
        Mock Get-PurviewEDiscoveryCaseAdmin {
            [pscustomobject]@{ Identity = 'first@example.test' }
            [pscustomobject]@{ Identity = 'first@example.test'; UserPrincipalName = 'second@example.test' }
        } -ModuleName PurviewInternals
        { Update-PurviewEDiscoveryCaseAdmin -Users 'first@example.test', 'second@example.test' -PassThru -Confirm:$false } |
            Should -Throw '*could not confirm the administrator list*'
        Should -Invoke Get-PurviewEDiscoveryCaseAdmin -ModuleName PurviewInternals -Exactly -Times 3 -ParameterFilter {
            $TenantId -eq 'active-tenant'
        }
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Exactly -Times 2
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }
}
