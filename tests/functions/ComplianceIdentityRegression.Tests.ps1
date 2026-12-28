Describe 'Compliance identity and ownership round trips' {
    BeforeEach {
        $fixture = @{ Response = @{ value = @() } }
        Mock Resolve-PurviewSessionTenantId { 'offline' } -ModuleName PurviewInternals
        Mock Start-Sleep {} -ModuleName PurviewInternals
        Mock Invoke-PurviewAdminApiCommand {
            if ($CmdletName -eq 'Get-JournalRule') { return @{ value = @() } }
            return ,$fixture.Response
        } -ModuleName PurviewInternals
    }

    It 'keeps the assigned GUID for same-named retention rules under different policies' {
        $id = '11111111-1111-1111-1111-111111111111'
        $fixture.Response = @{ value = @(
            @{ Name = 'Shared'; Identity = 'Shared'; Guid = $id; Policy = 'First' }
            @{ Name = 'Shared'; Identity = 'Shared'; Guid = '22222222-2222-2222-2222-222222222222'; Policy = 'Second' }
        ) }
        $rule = Get-PurviewRetentionRule -Policy First -Identity $id
        $rule | Set-PurviewRetentionRule -Comment Updated -Confirm:$false
        $rule | Remove-PurviewRetentionRule -Confirm:$false
        foreach ($verb in 'Set', 'Remove') {
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $CmdletName -eq "$verb-RetentionComplianceRule" -and $Parameters.Identity -eq $id
            }
        }
    }

    It 'rejects an assigned rule ID reused across policies before applying the policy filter' {
        $fixture.Response = @{ value = @(
            @{ RuleId = 'shared-id'; Policy = 'First' }
            @{ RuleId = 'shared-id'; Policy = 'Second' }
        ) }
        { Get-PurviewRetentionRule -Policy First | Remove-PurviewRetentionRule -Confirm:$false } | Should -Throw '*Ambiguous rule*'
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 0 -ParameterFilter {
            $CmdletName -eq 'Remove-RetentionComplianceRule'
        }
    }

    It 'stops policy-scoped name-only or conflicting inputs before either mutation' {
        foreach ($record in @(
            @{ Name = 'Shared'; Identity = 'Shared'; Policy = 'First' }
            @{ Name = 'Shared'; RuleId = 'assigned'; Policy = @('First', 'Second') }
        )) {
            { $record | Set-PurviewRetentionRule -Comment Updated -Confirm:$false } | Should -Throw '*policy*'
            { $record | Remove-PurviewRetentionRule -Confirm:$false } | Should -Throw '*policy*'
        }
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'round trips policy aliases and rejects conflicting ownership without repeating the write' {
        $policyId = '11111111-1111-1111-1111-111111111111'
        $fixture.Response = @{ value = @(@{ RuleId = 'rule'; Policy = @('First', $policyId) }) }
        $rule = Get-PurviewRetentionRule -Policy First
        ($rule | Set-PurviewRetentionRule -Comment Updated -PassThru -Confirm:$false).RuleId | Should -Be rule
        $fixture.Response = @{ value = @(@{ RuleId = 'rule'; Policy = @('Second', $policyId) }) }
        { $rule | Set-PurviewRetentionRule -Comment Updated -PassThru -Confirm:$false } | Should -Throw '*could not confirm*'
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter {
            $CmdletName -eq 'Set-RetentionComplianceRule'
        }
    }

    It 'rejects matching acknowledgement and readback for another opaque tag' {
        $fixture.Response = @{ value = @(@{ TagId = 'tag-B'; Name = 'Other' }) }
        { Set-PurviewRetentionLabel -Identity tag-A -Comment Updated -PassThru -Confirm:$false } | Should -Throw '*could not confirm*'
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $CmdletName -eq 'Set-ComplianceTag'
        }
    }

    It 'rejects a search envelope with a conflicting outer SearchId (encoded <Encoded>)' -ForEach @(
        @{ Encoded = $true }
        @{ Encoded = $false }
    ) {
        $fixture.Response = @{ SearchId = 'outer'; ResultData = @(@{ SearchId = 'inner' }) }
        if ($Encoded) { $fixture.Response.ResultData = '[{"SearchId":"inner"}]' }
        { Get-PurviewComplianceSearch | Start-PurviewComplianceSearch -Confirm:$false } | Should -Throw '*Ambiguous*'
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 0 -ParameterFilter {
            $CmdletName -eq 'Start-ComplianceSearch'
        }
    }

    It 'filters immutable identities for <Getter>' -ForEach @(
        @{ Getter = 'Get-PurviewComplianceSearch' }
        @{ Getter = 'Get-PurviewCaseHoldRule' }
        @{ Getter = 'Get-PurviewAuditLogRetentionPolicy' }
    ) {
        foreach ($id in 'opaque', '11111111-1111-1111-1111-111111111111') {
            $fixture.Response = @{ value = @(@{ ImmutableIdentity = $id }, @{ ImmutableIdentity = 'other' }) }
            @(& $Getter -Identity $id).ImmutableIdentity | Should -Be @($id)
        }
    }

    It 'passes <Field> from Get to Set for transport rules' -ForEach @(
        @{ Field = 'ExchangeObjectId' }
        @{ Field = 'ImmutableIdentity' }
    ) {
        $fixture.Response = @{ value = @(@{ $Field = 'opaque' }) }
        Get-PurviewTransportRule -Identity opaque | Set-PurviewTransportRule -Comments Updated -Confirm:$false
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $CmdletName -eq 'Set-TransportRule' -and $Parameters.Identity -eq 'opaque'
        }
    }

    It 'selects only the named role group when another contains a role with that name' {
        Mock Get-PurviewPageHeader { @{} } -ModuleName PurviewInternals
        Mock Invoke-PurviewRegisteredRoute {
            @{ RoleIdentifier = @{ Name = 'Pilot'; RoleId = 'target' } }
            @{ RoleIdentifier = @{ Name = 'Other'; RoleId = 'other' }; RBACRoleIdentifiers = @(@{ Name = 'Pilot' }) }
        } -ModuleName PurviewInternals
        @(Get-PurviewRoleGroup -Name Pilot).RoleId | Should -Be @('target')
    }

    It 'reports the same journal configuration for <Shape>' -ForEach @(
        @{ Shape = 'value' }
        @{ Shape = 'ResultData' }
        @{ Shape = 'array' }
    ) {
        $rows = @(@{ VoicemailJournalingEnabled = $true; JournalingReportNdrTo = 'mail@example.test' })
        $fixture.Response = $rows
        if ($Shape -ne 'array') { $fixture.Response = @{ $Shape = $rows } }
        (Get-PurviewTransportJournalingConfig).VoicemailJournalingEnabled | Should -BeTrue
        $summary = Get-PurviewJournalRule
        $summary.VoicemailJournalingEnabled | Should -BeTrue
        $summary.AlternateJournalingMailbox | Should -Be 'mail@example.test'
        $fixture.Response = @{ value = @($rows[0], @{ VoicemailJournalingEnabled = $false }) }
        { Get-PurviewJournalRule } | Should -Throw '*Ambiguous configuration*'
    }
}
