[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester passes the BeforeDiscovery collection cases to It.')]
param()

Describe 'Null entries in Purview collection responses' {
    BeforeDiscovery {
        $collectionCases = foreach ($getter in @(
            'Get-PurviewAdaptiveScope'
            'Get-PurviewInformationBarrierPolicy'
            'Get-PurviewInformationBarrierSegment'
            'Get-PurviewInformationBarrierPolicyApplication'
            'Get-PurviewAlertPolicy'
            'Get-PurviewDlpEmailTemplate'
            'Get-PurviewRetentionLabelPolicy'
            'Get-PurviewExchangeRetentionPolicy'
            'Get-PurviewJournalRule'
        )) {
            foreach ($shape in 'null response', 'null member', 'null entry', 'mixed entries') {
                @{ Getter = $getter; Shape = $shape }
            }
        }
    }

    It '<Getter> omits null entries for <Shape>' -ForEach $collectionCases {
        InModuleScope PurviewInternals -Parameters @{ Getter = $Getter; Shape = $Shape } {
            param($Getter, $Shape)

            $isExchange = $Getter -in @('Get-PurviewExchangeRetentionPolicy', 'Get-PurviewJournalRule')
            $member = if ($isExchange) { 'value' } else { 'ResultData' }
            $record = [pscustomobject]@{ Name = 'Offline fixture'; DisplayName = 'Offline fixture'; HasRules = $true }
            $script:nullCollectionFixture = switch ($Shape) {
                'null response' { $null }
                'null member' { [pscustomobject]@{ $member = $null } }
                'null entry' { @{ $member = @($null) } }
                'mixed entries' { @{ $member = @($null, $record, $null) } }
            }

            try {
                Mock Get-PurviewPageHeader { @{} }
                Mock Get-PurviewPortalRequestHeader { @{} }
                Mock Invoke-PurviewRegisteredRoute { $script:nullCollectionFixture }
                Mock Invoke-PurviewAdminApiCommand {
                    if ($CmdletName -eq 'Get-TransportConfig') {
                        return [pscustomobject]@{ value = @([pscustomobject]@{ VoicemailJournalingEnabled = $true }) }
                    }
                    $script:nullCollectionFixture
                }
                $rows = @(& $Getter -ErrorAction Stop)
                $expected = if ($Shape -eq 'mixed entries') { 1 } else { 0 }
                if ($Getter -eq 'Get-PurviewJournalRule') {
                    $rows.Count | Should -Be 1
                    $rows[0].RuleCount | Should -Be $expected
                    $rows[0].HasRules | Should -Be ($expected -gt 0)
                    $rows[0].VoicemailJournalingEnabled | Should -BeTrue
                    $rows = $rows[0].JournalRules
                }
                $rows.Count | Should -Be $expected
                if ($expected) {
                    ($rows[0].Name ?? $rows[0].ApplicationId) | Should -BeExactly 'Offline fixture'
                }
            } finally {
                Remove-Variable -Name nullCollectionFixture -Scope Script
            }
        }
    }

    It 'returns the expected email templates among null entries <Scenario>' -ForEach @(
        @{ Scenario = 'without a filter'; Filter = @{}; Expected = @('Alpha', 'Bravo') }
        @{ Scenario = 'with the Alpha filter'; Filter = @{ Name = 'Alpha' }; Expected = @('Alpha') }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Filter = $Filter; Expected = $Expected } {
            param($Filter, $Expected)

            Mock Get-PurviewPortalRequestHeader { @{} }
            Mock Invoke-PurviewRegisteredRoute {
                $alpha = [pscustomobject]@{ Name = 'Alpha' }
                $bravo = [pscustomobject]@{ TemplateName = 'Bravo' }
                [pscustomobject]@{ ResultData = @($null, $alpha, $null, $bravo, $null) }
            }

            $templates = @(Get-PurviewDlpEmailTemplate @Filter -ErrorAction Stop)
            $templates.Count | Should -Be $Expected.Count
            ($templates.Name -join ',') | Should -BeExactly ($Expected -join ',')
        }
    }
}
