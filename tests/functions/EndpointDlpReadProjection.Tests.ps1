Describe 'Endpoint DLP read projections' {
    BeforeEach {
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{} } -ParameterFilter { $Page -eq 'EndpointDlp' }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{
                ResultData = @([pscustomobject]@{
                    EndpointDlpGlobalSettingsPsws = @(
                        '{"Setting":"CloudAppMode","Value":"Block"}'
                        '{"Setting":"CloudAppRestrictionList","Value":"example.test"}'
                    )
                })
            }
        } -ParameterFilter { $Name -eq 'GetDlpSetting' }
    }

    It 'preserves the full restriction mode with one configured mode' {
        $domain = Get-PurviewEndpointDlpCloudServiceDomain
        $domain.ServiceDomain | Should -BeExactly 'example.test'
        $domain.RestrictionMode | Should -BeExactly 'Block'
    }

    It 'emits no rows when <Command> has no settings' -ForEach @(
        @{ Command = 'Get-PurviewEndpointDlpUnallowedApplication' }
        @{ Command = 'Get-PurviewEndpointDlpUnallowedBrowser' }
    ) {
        @(& $Command) | Should -HaveCount 0
    }
}

Describe 'Endpoint DLP cloud domain changes' {
    BeforeEach {
        $fixture = @{
            Rows = @(
                '{"Setting":"CloudAppMode","Value":"Block","Extra":1}'
                '{"Setting":"CloudAppRestrictionList", "Value":{"Domain":"Keep.test","Details":1},"Extra":2}'
                '{"Setting":"CloudAppRestrictionList","Value":"remove.test","Extra":3}'
                '{"Setting":"CloudAppRestrictionList","Value":"{\"Host\":\"encoded.test\"}"}'
                '{}'
            )
        }
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{} }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{ EndpointDlpGlobalSettingsPsws = $fixture.Rows }
        }
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals {
            $fixture.Sent = $Parameters.EndpointDlpGlobalSettingsPsws
        }
    }

    It 'preserves original wire rows and adds each new domain only once' {
        Set-PurviewEndpointDlpCloudServiceDomain -Domain 'keep.test','ENCODED.test','New.test','NEW.test' -Confirm:$false
        $fixture.Sent.Count | Should -Be 6
        $fixture.Sent[0..4] | Should -BeExactly $fixture.Rows
        ($fixture.Sent[5] | ConvertFrom-Json).Value | Should -BeExactly 'New.test'
    }

    It 'does not write case-only duplicates in a large list' {
        $fixture.Rows += @(1..1000 | ForEach-Object { '{"Setting":"CloudAppRestrictionList","Value":"site' + $_ + '.test"}' })
        Set-PurviewEndpointDlpCloudServiceDomain -Domain 'SITE1000.test' -Confirm:$false
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It 'preserves unrelated rows when removing a scalar or structured domain' {
        Remove-PurviewEndpointDlpCloudServiceDomain -Domain 'REMOVE.test' -Confirm:$false
        $fixture.Sent | Should -BeExactly $fixture.Rows[0,1,3,4]
        Get-PurviewEndpointDlpCloudServiceDomain -Domain 'Keep.test' |
            Remove-PurviewEndpointDlpCloudServiceDomain -Confirm:$false
        $fixture.Sent | Should -BeExactly $fixture.Rows[0,2,3,4]
    }

    It 'changes only the mode value and keeps metadata' {
        Set-PurviewEndpointDlpCloudServiceDomain -Domain 'keep.test' -RestrictionMode Allow -Confirm:$false
        $mode = $fixture.Sent[0] | ConvertFrom-Json
        $mode.Value | Should -Be Allow
        $mode.Extra | Should -Be 1
        $fixture.Sent[1..4] | Should -BeExactly $fixture.Rows[1..4]
    }

    It 'stops before dispatch on <Kind>' -ForEach @(
        @{ Kind = 'array-valued domain'; Row = '{"Setting":"CloudAppRestrictionList","Value":{"Domain":["other.test"]}}' }
        @{ Kind = 'singleton object array'; Row = '{"Setting":"CloudAppRestrictionList","Value":[{"Domain":"other.test"}]}' }
    ) {
        $fixture.Rows += $Row
        { Set-PurviewEndpointDlpCloudServiceDomain -Domain 'new.test' -Confirm:$false } | Should -Throw '*Unreadable*'
        { Remove-PurviewEndpointDlpCloudServiceDomain -Domain '*' -Confirm:$false } | Should -Throw '*Unreadable*'
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It 'previews the mode change across the entire resulting list' {
        $manifest = Join-Path $PSScriptRoot '../../PurviewInternals/PurviewInternals.psd1'
        $preview = & (Get-Process -Id $PID).Path -NoProfile -NonInteractive -Command {
            param($Path)
            $ErrorActionPreference = 'Stop'
            Import-Module $Path
            & (Get-Module PurviewInternals) {
                function Invoke-PurviewAdminApiCommand { throw 'Unexpected write' }
                function Get-PurviewPageHeader { @{} }
                function Invoke-PurviewRegisteredRoute {
                    [pscustomobject]@{ EndpointDlpGlobalSettingsPsws = @(
                        '{"Setting":"CloudAppMode","Value":"Block"}'
                        '{"Setting":"CloudAppRestrictionList","Value":"one.test"}'
                        '{"Setting":"CloudAppRestrictionList","Value":"two.test"}'
                    ) }
                }
                Set-PurviewEndpointDlpCloudServiceDomain -Domain 'three.test' -RestrictionMode Allow -WhatIf
            }
        } -Args $manifest
        $LASTEXITCODE | Should -Be 0
        ($preview -join ' ') | Should -Match 'Block -> Allow across 3 domains'
    }

    It 'reports evidence status as <Status> for <Flag>' -ForEach @(
        @{ Flag = $null; Status = 'unknown' }
        @{ Flag = 'invalid'; Status = 'unknown' }
        @{ Flag = $true; Status = 'enabled' }
        @{ Flag = $false; Status = 'disabled' }
    ) {
        if ($null -ne $Flag) {
            $fixture.Rows += (@{ Setting = 'EvidenceStoreSettings'; Value = @{ FileEvidenceIsEnabled = $Flag } } | ConvertTo-Json -Compress)
        }
        (Get-PurviewEndpointDlpEvidenceCollectionSetting).Description | Should -Match $Status
    }
}
