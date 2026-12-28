[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester consumes the discovery variables as test data.')]
param()

Describe 'Exchange accepted domain writes' {
    BeforeDiscovery {
        $operations = @(
            @{ Verb = 'New'; Fields = @{ Name = 'Pilot'; DomainName = 'example.org'; DomainType = 'Authoritative' } }
            @{ Verb = 'Set'; Fields = @{ DomainType = 'InternalRelay'; MakeDefault = $true; MatchSubDomains = $true; OutboundOnly = $false } }
            @{ Verb = 'Remove'; Fields = @{} }
        )
        $targeted = $operations.Where({ $_.Verb -ne 'New' })
        $readbacks = $operations.Where({ $_.Verb -ne 'Remove' })
    }

    BeforeEach {
        $Command = "$Verb-PurviewAcceptedDomain"
        $Backend = "$Verb-AcceptedDomain"
        $writeArgs = $Fields.Clone()
        if ($Verb -ne 'New') { $writeArgs.Identity = 'Pilot' }
        $fixture = @{
            WriteReply = '{"value":[]}'
            DefaultRead = '[]'
            DriftCommand = ''
            Connection = [pscustomobject]@{ TenantId = 'active-tenant' }
            Requests = [System.Collections.Generic.List[object]]::new()
        }
        InModuleScope PurviewInternals -Parameters @{ Connection = $fixture.Connection } {
            $script:acceptedDomainConnection = @{
                Session = $script:purviewPortalSession
                Connection = $script:purviewPortalConnection
                Headers = $script:purviewPortalHeaders
            }
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession.Headers['X-ServiceType'] = 'inherited-session'
            $script:purviewPortalSession.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'fixture-token', '/', 'purview.microsoft.com'))
            $script:purviewPortalConnection = $Connection
            $script:purviewPortalHeaders = @{ 'X-ServiceType' = 'inherited-portal' }
        }
        Mock Test-PurviewConnectionRefreshRequired { $false } -ModuleName PurviewInternals
        Mock Start-Sleep {} -ModuleName PurviewInternals
        Mock Invoke-WebRequest {
            $inputCommand = ($Body | ConvertFrom-Json -AsHashtable).CmdletInput
            $fixture.Requests.Add(@{
                    Command = $inputCommand.CmdletName
                    Parameters = $inputCommand.Parameters
                    Uri = $Uri
                    Method = $Method
                    Page = $Headers['x-clientpage']
                    Referer = $Headers.Referer
                    ServiceType = $Headers['x-servicetype']
                    SessionServiceType = $WebSession.Headers['x-servicetype']
                })
            if ($inputCommand.CmdletName -eq $fixture.DriftCommand) {
                $fixture.Connection.TenantId = 'changed-tenant'
            }
            $content = if ($inputCommand.CmdletName -notlike 'Get-*') { $fixture.WriteReply }
            else { $fixture.DefaultRead }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $content }
        } -ModuleName PurviewInternals
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:acceptedDomainConnection.Session
            $script:purviewPortalConnection = $script:acceptedDomainConnection.Connection
            $script:purviewPortalHeaders = $script:acceptedDomainConnection.Headers
            Remove-Variable acceptedDomainConnection -Scope Script
        }
    }

    It '<Verb>-PurviewAcceptedDomain previews locally and sends the exact Exchange payload on approval' -ForEach $operations {
        $extras = @{ Keys = 'extra'; OtherOption = @{ Mode = 'sample' } }
        $expected = $writeArgs + $extras
        if ($Verb -eq 'Remove') {
            $expected.Confirm = $false
            (Get-Command $Command).CmdletBinding | Should -BeTrue
            (Get-Command $Command).ScriptBlock.Attributes.ConfirmImpact | Should -Be 'High'
        }
        @(& $Command @writeArgs -AdditionalParameters $extras -WhatIf).Count | Should -Be 0
        $fixture.Requests.Count | Should -Be 0
        @(& $Command @writeArgs -AdditionalParameters $extras -TenantId selected -Confirm:$false).Count | Should -Be 0
        $fixture.Requests.Count | Should -Be 1
        $request = $fixture.Requests[0]
        $request.Command | Should -BeExactly $Backend
        $request.Method | Should -Be 'Post'
        $request.Uri.AbsolutePath | Should -BeExactly '/apiproxy/admin/Beta/selected/InvokeCommand'
        $request.Page | Should -BeExactly 'AcceptedDomains'
        $request.Referer | Should -BeExactly "https://purview.microsoft.com/mailflow/accepteddomains"
        $request.ServiceType | Should -BeNullOrEmpty
        $request.SessionServiceType | Should -BeNullOrEmpty
        $request.Parameters.psbase.Count | Should -Be $expected.psbase.Count
        foreach ($key in $expected.psbase.Keys) {
            $request.Parameters.Contains($key) | Should -BeTrue
            (ConvertTo-Json -InputObject $request.Parameters[$key] -Compress) |
                Should -BeExactly (ConvertTo-Json -InputObject $expected[$key] -Compress)
        }
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Headers['x-servicetype'] | Should -BeExactly 'inherited-session'
            $script:purviewPortalHeaders['x-servicetype'] | Should -BeExactly 'inherited-portal'
        }
    }

    It '<Verb>-PurviewAcceptedDomain detects tenant drift after dispatch' -ForEach $operations {
        $fixture.DriftCommand = $Backend
        { & $Command @writeArgs -TenantId selected -Confirm:$false } | Should -Throw '*connection changed*'
        $fixture.Requests.Count | Should -Be 1
    }

    It '<Verb>-PurviewAcceptedDomain blocks reserved additional parameters' -ForEach $operations {
        $reserved = 'Identity', 'Name', 'Confirm', 'TenantId', 'Raw', 'PassThru', 'ExchangeObjectId', 'ExcludeServiceTypeHeader', 'AdditionalHeaders'
        foreach ($key in ($reserved + @($Fields.Keys))) {
            { & $Command @writeArgs -AdditionalParameters @{ Keys = 'shadow'; $key = 'bad' } -Confirm:$false } |
                Should -Throw '*reserved parameter*'
        }
        $fixture.Requests.Count | Should -Be 0
    }

    It '<Verb>-PurviewAcceptedDomain returns validated Raw envelopes and arrays without a read' -ForEach $operations {
        $fixture.WriteReply = '{"value":[{"Name":"Pilot"}]}'
        (& $Command @writeArgs -Raw -Confirm:$false).value[0].Name | Should -Be Pilot
        $fixture.WriteReply = '[{"Name":"Pilot"}]'
        $result = & $Command @writeArgs -Raw -Confirm:$false
        ($result -is [array]) | Should -BeTrue
        $result[0].Name | Should -Be Pilot
        $fixture.Requests.Count | Should -Be 2
        $fixture.WriteReply = '{"Name":"Wrong"}'
        { & $Command @writeArgs -Raw -Confirm:$false } | Should -Throw '*acknowledgement*'
    }

    It '<Verb>-PurviewAcceptedDomain rejects malformed acknowledgements even without PassThru' -ForEach $operations {
        foreach ($reply in @(
            '{"Name":"Other"}'
            '{"Name":"Other","Identity":"Pilot"}'
            '{"Name":"Pilot","Identity":"bad\nname"}'
            '{"Name":"Pilot","Guid":["bad"]}'
            '{"Name":"Pilot","DisplayName":"bad\nname"}'
            '{"Name":"Pilot","details":[{"error":{"message":"private"}}]}'
            '{"value":[{"Name":"Pilot"},null]}'
            '{"value":[{"Name":"Pilot"},{"Name":"Pilot"}]}'
            '{"value":{"Name":"Pilot"}}'
            '{"Role":"owner","value":[]}'
            '{"value":[{"Unrelated":true}]}'
        )) {
            $fixture.WriteReply = $reply
            { & $Command @writeArgs -Confirm:$false } | Should -Throw
        }
        $fixture.Requests.Count | Should -Be 11
    }

    It '<Verb>-PurviewAcceptedDomain verifies a unique record on the same tenant and Exchange route' -ForEach $readbacks {
        { & $Command @writeArgs -Raw -PassThru } | Should -Throw '*-Raw*'
        $fixture.DefaultRead = '{"value":[{"Name":"Pilot","DomainName":"EXAMPLE.ORG","ExchangeObjectId":"one"},{"Name":"Other"}]}'
        (& $Command @writeArgs -TenantId selected -PassThru).ExchangeObjectId | Should -Be one
        $fixture.Requests.Count | Should -Be 2
        $read = $fixture.Requests[1]
        $read.Command | Should -BeExactly 'Get-AcceptedDomain'
        $read.Uri.AbsolutePath | Should -Match '/selected/InvokeCommand$'
        $read.Page | Should -BeExactly 'AcceptedDomains'
        $read.Referer | Should -BeExactly "https://purview.microsoft.com/mailflow/accepteddomains"
        $read.ServiceType | Should -BeNullOrEmpty
        $read.SessionServiceType | Should -BeNullOrEmpty
        $fixture.WriteReply = '{"Name":"Pilot","ExchangeObjectId":"different"}'
        { & $Command @writeArgs -PassThru } | Should -Throw '*could not confirm*'
        $fixture.Requests.Count | Should -Be 6
    }

    It 'rejects contradictory create acknowledgements before emitting output or reading back' -ForEach $operations.Where({ $_.Verb -eq 'New' }) {
        $fixture.WriteReply = '{"value":[{"Name":"Pilot","DomainName":"other.test"}]}'
        { & $Command @writeArgs } | Should -Throw '*acknowledgement*'
        { & $Command @writeArgs -Raw } | Should -Throw '*acknowledgement*'
        { & $Command @writeArgs -PassThru } | Should -Throw '*acknowledgement*'
        $fixture.WriteReply = '{"Name":"Pilot","DomainName":["example.org"]}'
        { & $Command @writeArgs } | Should -Throw '*DomainName*'
        $fixture.WriteReply = '{"DomainName":"other.test","value":[]}'
        { & $Command @writeArgs } | Should -Throw '*ambiguous*'
        $fixture.Requests.Where({ $_.Command -eq 'Get-AcceptedDomain' }).Count | Should -Be 0
    }

    It 'requires matching domain evidence on create readback even when the assigned ID matches' -ForEach $operations.Where({ $_.Verb -eq 'New' }) {
        $fixture.WriteReply = '{"Name":"Pilot","DomainName":"EXAMPLE.ORG","ExchangeObjectId":"one"}'
        $fixture.DefaultRead = '[{"Name":"Pilot","DomainName":"other.test","ExchangeObjectId":"one"}]'
        { & $Command @writeArgs -PassThru } | Should -Throw '*could not confirm*'
        $fixture.DefaultRead = '[{"Name":"Pilot","ExchangeObjectId":"one"}]'
        { & $Command @writeArgs -PassThru } | Should -Throw '*could not confirm*'
        $fixture.DefaultRead = '[{"Name":"Pilot","DomainName":"example.org","ExchangeObjectId":"one"}]'
        (& $Command @writeArgs -PassThru).DomainName | Should -BeExactly 'example.org'
    }

    It '<Verb>-PurviewAcceptedDomain rejects malformed DomainName on a filtered-out sibling' -ForEach $targeted {
        foreach ($badDomain in '"si\nb.test"', '["sib.test"]', '{"Name":"sib.test"}', 'null', '1') {
            $fixture.DefaultRead = '{"value":[{"Name":"Pilot","DomainName":"example.org"},{"Name":"Sibling","DomainName":' + $badDomain + '}]}'
            { Get-PurviewAcceptedDomain -DomainName example.org | & $Command @Fields -Confirm:$false } | Should -Throw '*DomainName*'
            { Get-PurviewAcceptedDomain -Raw } | Should -Throw '*DomainName*'
            { (ConvertFrom-Json $fixture.DefaultRead) | & $Command @Fields -Confirm:$false } | Should -Throw '*DomainName*'
        }
        $fixture.Requests.Where({ $_.Command -ne 'Get-AcceptedDomain' }).Count | Should -Be 0
    }

    It '<Verb>-PurviewAcceptedDomain resolves assigned identifiers ahead of display names' -ForEach $targeted {
        $fixture.DefaultRead = '[{"Identity":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","ExchangeObjectId":"first"},{"Name":"Two","Guid":"second"},{"Name":"Three","ImmutableId":"third"}]'
        Get-PurviewAcceptedDomain | & $Command @Fields -Confirm:$false
        $fixture.Requests.Count | Should -Be 4
        $fixture.Requests[1].Parameters.Identity | Should -BeExactly first
        $fixture.Requests[2].Parameters.Identity | Should -BeExactly second
        $fixture.Requests[3].Parameters.Identity | Should -BeExactly third
    }

    It '<Verb>-PurviewAcceptedDomain validates the entire collection before filtering or dispatch' -ForEach $targeted {
        foreach ($reply in @(
            '{"value":[{"Name":"Pilot"},{"Name":"Other","Guid":["bad"]}]}'
            '{"value":[{"Name":"Pilot"},{"Name":"X\nY","Guid":"ok"}]}'
            '{"value":[{"Name":"Pilot"},{"Identity":"X\u0000Y","ExchangeObjectId":"ok"}]}'
            '{"value":[{"Name":"Pilot"},{"Identity":"PILOT"}]}'
            '{"value":[{"Name":"Pilot","Id":"one"},{"Name":"pilot"}]}'
            '{"value":[{"Name":"Pilot"},{"Name":"Other","details":[{"code":"error"}]}]}'
            '{"value":{"Name":"Pilot"}}'
            '{"PolicyId":"outer","value":[{"Name":"Pilot"}]}'
            '{"Role":"outer","ResultData":[{"Name":"Pilot"}]}'
            '{"ErrorData":{"ErrorMessage":"error"},"value":[{"Name":"Pilot"}]}'
        )) {
            $fixture.DefaultRead = $reply
            { Get-PurviewAcceptedDomain -Name Pilot | & $Command @Fields -Confirm:$false } | Should -Throw
            { (ConvertFrom-Json $reply) | & $Command @Fields -Confirm:$false } | Should -Throw
        }
        $fixture.Requests.Where({ $_.Command -notlike 'Get-*' }).Count | Should -Be 0
    }

    It '<Verb>-PurviewAcceptedDomain only accepts assigned evidence for GUID filters and explicit GUID writes' -ForEach $targeted {
        $id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
        $fixture.DefaultRead = '[{"Name":"' + $id + '","Identity":"' + $id + '","Guid":"other"},{"Name":"Pilot","ExchangeObjectId":"' + $id + '"}]'
        Get-PurviewAcceptedDomain -Identity $id | & $Command @Fields -Confirm:$false
        $fixture.Requests.Count | Should -Be 2
        $fixture.Requests[1].Parameters.Identity | Should -BeExactly $id
        $fixture.WriteReply = '{"Name":"' + $id + '","Identity":"' + $id + '","Guid":"other"}'
        { & $Command @Fields -Identity $id -Confirm:$false } | Should -Throw '*acknowledgement*'
    }

    It '<Verb>-PurviewAcceptedDomain stops on a contradictory first acknowledgement' -ForEach $targeted {
        $fixture.DefaultRead = '[{"Name":"Pilot","ExchangeObjectId":"first"},{"Name":"Two","Guid":"second"}]'
        $fixture.WriteReply = '{"Name":"Pilot","ExchangeObjectId":"other"}'
        { Get-PurviewAcceptedDomain | & $Command @Fields -Confirm:$false } | Should -Throw '*acknowledgement*'
        $fixture.Requests.Count | Should -Be 2
    }

    It 'rejects malformed create fields before dispatch' -ForEach $operations.Where({ $_.Verb -eq 'New' }) {
        { New-PurviewAcceptedDomain -Name ' ' -DomainName example.org } | Should -Throw
        { New-PurviewAcceptedDomain -Name Pilot -DomainName "bad`nname" } | Should -Throw
        { New-PurviewAcceptedDomain -Name Pilot -DomainName example.org -DomainType Other } | Should -Throw
        $fixture.Requests.Count | Should -Be 0
    }

    It 'Set-PurviewAcceptedDomain requires a change and verifies a rename by assigned identity' -ForEach $operations.Where({ $_.Verb -eq 'Set' }) {
        { & $Command -Identity Pilot -MakeDefault:$false } | Should -Throw '*at least one update*'
        { & $Command -Identity Pilot -DomainType Other } | Should -Throw
        { & $Command -Identity Pilot -AdditionalParameters @{} } | Should -Throw '*at least one update*'
        { & $Command -Identity "bad`nname" -Name Other } | Should -Throw
        { & $Command -Identity Pilot -Name "bad`rname" } | Should -Throw
        $fixture.Requests.Count | Should -Be 0
        & $Command -Identity Pilot -MakeDefault:$false -AdditionalParameters @{ Extra = $false }
        $fixture.Requests[0].Parameters.Contains('MakeDefault') | Should -BeFalse
        $fixture.Requests[0].Parameters.Extra | Should -BeFalse
        $fixture.WriteReply = '{"Name":"New","ExchangeObjectId":"assigned"}'
        $fixture.DefaultRead = '[{"Name":"New","ExchangeObjectId":"assigned"}]'
        $result = [pscustomobject]@{ Name = 'Old'; ExchangeObjectId = 'assigned' } | & $Command -Name New -PassThru
        $result.Name | Should -Be New
        $fixture.DefaultRead = '[{"ExchangeObjectId":"assigned"}]'
        { & $Command -Identity Old -Name New -PassThru } | Should -Throw '*could not confirm*'
        $fixture.Requests[1].Parameters.Identity | Should -BeExactly assigned
        $fixture.Requests[1].Parameters.Name | Should -BeExactly New
    }
}

Describe 'Safe projections for role, compliance, connector, audit and tenant data' {
    BeforeEach {
        $fixture = @{}
        Mock Get-PurviewPageHeader { @{} } -ModuleName PurviewInternals
        Mock Get-PurviewPortalRequestHeader { @{} } -ModuleName PurviewInternals
        Mock Invoke-PurviewRegisteredRoute { $fixture[$Name] } -ModuleName PurviewInternals
    }

    It 'validates role flags before filtering and safely converts detail and assignment timestamps' {
        $group = [pscustomobject]@{
            DisplayName = 'Pilot'; IsEnabled = 'false'; IsBuiltIn = @($false); IsUserRole = 'unknown'
            CreationDateTime = '13:37'; LastModifiedDateTime = @('2026-01-15')
        }
        $fixture.GetPurviewRoleGroupDefinition = @($group, [pscustomobject]@{ DisplayName = 'Custom'; IsBuiltIn = 'false' })
        $fixture.GetPurviewRoleGroupDetail = $group
        $fixture.GetPurviewRoleGroupAssignment = @(
            [pscustomobject]@{ ValidTillDatetime = 'invalid' }
            [pscustomobject]@{ ValidTillDatetime = '2026-01-15T11:00:00+01:00' }
        )
        (Get-PurviewRoleGroup -Type Custom).DisplayName | Should -BeExactly 'Custom'
        $result = Get-PurviewRoleGroup -Name Pilot -Detailed
        $result.IsEnabled | Should -BeFalse
        $result.IsBuiltIn | Should -BeNullOrEmpty
        $result.IsCustom | Should -BeNullOrEmpty
        $result.IsUserRole | Should -BeFalse
        $result.CreatedDateTime | Should -BeNullOrEmpty
        $result.LastModifiedDateTime | Should -BeNullOrEmpty
        $result.Assignments[0].ValidTillDateTime | Should -BeNullOrEmpty
        $result.Assignments[1].ValidTillDateTime.ToString('o') | Should -Be '2026-01-15T10:00:00.0000000Z'
    }

    It 'requires confirmed false flags for custom and disabled <Getter> filters' -ForEach @(
        @{ Getter = 'Get-PurviewRoleGroup'; Route = 'GetPurviewRoleGroupDefinition' }
        @{ Getter = 'Get-PurviewRoleDefinition'; Route = 'GetPurviewRoleDefinition' }
    ) {
        $fixture[$Route] = @(
            [pscustomobject]@{ DisplayName = 'Missing' }
            [pscustomobject]@{ DisplayName = 'Null'; IsBuiltIn = $null; IsEnabled = $null }
            [pscustomobject]@{ DisplayName = 'Invalid'; IsBuiltIn = 'no'; IsEnabled = 'no' }
            [pscustomobject]@{ DisplayName = 'Array'; IsBuiltIn = @($false); IsEnabled = @($false) }
            [pscustomobject]@{ DisplayName = 'BuiltIn'; IsBuiltIn = $true; IsEnabled = 'true' }
            [pscustomobject]@{ DisplayName = 'Custom'; IsBuiltIn = $false; IsEnabled = 'false' }
            [pscustomobject]@{ DisplayName = 'Disabled'; IsBuiltIn = 'true'; IsEnabled = $false }
        )
        $rows = @(& $Getter)
        foreach ($row in $rows[0..3]) {
            if ($Getter -eq 'Get-PurviewRoleGroup') {
                $row.IsCustom | Should -BeNullOrEmpty
                $row.IsBuiltIn | Should -BeNullOrEmpty
            }
            else {
                $row.IsCustom | Should -BeFalse
                $row.IsBuiltIn | Should -BeFalse
            }
            $row.IsEnabled | Should -BeNullOrEmpty
        }
        @(& $Getter -Type Custom).DisplayName | Should -Be @('Custom')
        @(& $Getter -Type BuiltIn).DisplayName | Should -Be @('BuiltIn', 'Disabled')
        @(& $Getter -DisabledOnly).DisplayName | Should -Be @('Custom', 'Disabled')
    }

    It 'rechecks disabled and custom filters against the detailed group' {
        $fixture.GetPurviewRoleGroupDefinition = [pscustomobject]@{ IsEnabled = $false; IsBuiltIn = $false }
        $fixture.GetPurviewRoleGroupDetail = [pscustomobject]@{ IsEnabled = 'invalid'; IsBuiltIn = $null }
        @(Get-PurviewRoleGroup -DisabledOnly -Detailed).Count | Should -Be 0
        @(Get-PurviewRoleGroup -Type Custom -Detailed).Count | Should -Be 0
    }

    It 'classifies nested roles using only parsed flags' {
        $ids = @([pscustomobject]@{ RoleId = 'first' }, [pscustomobject]@{ RoleId = 'second' })
        $group = [pscustomobject]@{ DisplayName = 'Pilot'; RBACRoleIdentifiers = $ids }
        $fixture.GetPurviewRoleGroupDefinition = $group
        $fixture.GetPurviewRoleGroupDetail = $group
        $fixture.GetPurviewRoleGroupAssignment = @()
        $fixture.GetPurviewRoleDefinition = @(
            [pscustomobject]@{ RoleIdentifier = $ids[0]; IsBuiltIn = 'false'; IsEnabled = 'false' }
            [pscustomobject]@{ RoleIdentifier = $ids[1]; IsBuiltIn = @($true); IsEnabled = 'invalid' }
        )
        $roles = (Get-PurviewRoleGroup -Detailed).Roles
        $roles[0].IsCustom | Should -BeTrue
        $roles[0].IsBuiltIn | Should -BeFalse
        $roles[0].IsEnabled | Should -BeFalse
        $roles[1].IsCustom | Should -BeFalse
        $roles[1].IsBuiltIn | Should -BeFalse
        $roles[1].IsEnabled | Should -BeNullOrEmpty
    }

    It 'counts only confirmed system policies and validates overview flags' {
        Mock Get-PurviewCommunicationComplianceServiceSetting {
            [pscustomobject]@{ IsMaintenanceMode = 'false'; ShouldRedirectToCcs = @($true) }
        } -ModuleName PurviewInternals
        Mock Get-PurviewCommunicationComplianceSetting {} -ModuleName PurviewInternals
        Mock Test-PurviewCommunicationComplianceCapability {} -ModuleName PurviewInternals
        $fixture.GetCommunicationCompliancePolicy = [pscustomobject]@{ value = @(
            [pscustomobject]@{ Name = 'System'; IsSystemPolicy = 'true' }
            [pscustomobject]@{ Name = 'Custom'; IsSystemPolicy = 'false' }
            [pscustomobject]@{ Name = 'Invalid'; IsSystemPolicy = 'yes' }
            [pscustomobject]@{ Name = 'Array'; IsSystemPolicy = @($true) }
            [pscustomobject]@{ Name = 'Null'; IsSystemPolicy = $null }
            [pscustomobject]@{ Name = 'Missing' }
        ) }
        $fixture.GetCommunicationComplianceNoticeTemplate = [pscustomobject]@{ value = @() }
        (Get-PurviewCommunicationCompliancePolicy -SystemOnly).Name | Should -BeExactly 'System'
        $overview = Get-PurviewCommunicationComplianceOverview
        $overview.SystemPolicyCount | Should -Be 1
        $overview.CustomPolicyCount | Should -Be 1
        $overview.PolicyCount | Should -Be 6
        foreach ($policy in $overview.Policies[2..5]) {
            $policy.IsSystemPolicy | Should -BeNullOrEmpty
        }
        $overview.IsMaintenanceMode | Should -BeFalse
        $overview.ShouldRedirectToCcs | Should -BeFalse
    }

    It 'keeps notice templates with invalid dates and converts complete timestamps to UTC' {
        $fixture.GetCommunicationComplianceNoticeTemplate = [pscustomobject]@{ value = @(
            [pscustomobject]@{ CreatedDateTime = '2026-02-29'; LastModifiedDateTime = @('2026-01-15') }
            [pscustomobject]@{ CreatedDateTime = '2026-01-15T10:00:00Z'; LastModifiedDateTime = '13:00' }
        ) }
        $templates = Get-PurviewCommunicationComplianceNoticeTemplate
        $templates[0].CreatedDateTime | Should -BeNullOrEmpty
        $templates[0].LastModifiedDateTime | Should -BeNullOrEmpty
        $templates[1].CreatedDateTime.Kind | Should -Be 'Utc'
        $templates[1].LastModifiedDateTime | Should -BeNullOrEmpty
    }

    It 'does not include malformed or false flags in connector filters' {
        Mock Invoke-PurviewProxyRequest {
            [pscustomobject]@{ Results = @([pscustomobject]@{
                IsBuiltIn = 'false'; IsInPreview = @($true); IsPartnerBuilt = 1
                IsJobCreationDisabled = 'no'; DefaultAutomaticMappingStatus = 'true'
            }) }
        } -ModuleName PurviewInternals
        $connector = Get-PurviewDataConnector
        $connector.IsBuiltIn | Should -BeFalse
        $connector.IsInPreview | Should -BeFalse
        $connector.IsPartnerBuilt | Should -BeFalse
        $connector.IsJobCreationDisabled | Should -BeFalse
        $connector.DefaultAutomaticMappingStatus | Should -BeTrue
        @(Get-PurviewDataConnector -PreviewOnly).Count | Should -Be 0
    }

    It 'rejects malformed audit overview flags' {
        Mock Get-PurviewAdminAuditLogConfig {
            [pscustomobject]@{ UnifiedAuditLogIngestionEnabled = @($true) }
        } -ModuleName PurviewInternals
        Mock Get-PurviewAuditStatus { $true } -ModuleName PurviewInternals
        Mock Get-PurviewAuditSearchResult {
            [pscustomobject]@{ HasMorePages = 'false'; Records = @() }
        } -ModuleName PurviewInternals
        $overview = Get-PurviewAuditOverview
        $overview.UnifiedAuditLogEnabled | Should -BeFalse
        $overview.SearchHasMorePages | Should -BeFalse
        $overview.SearchSummary.HasMorePages | Should -BeFalse
        $overview.AuditEnabled | Should -BeTrue
    }

    It 'ignores malformed <Field> values when summarizing audit dates' -ForEach @(
        @{ Field = 'CreatedTimeUtc' }
        @{ Field = 'CreationTime' }
        @{ Field = 'CreationDate' }
    ) {
        $records = @(
            [pscustomobject]@{ $Field = '13:37' }
            [pscustomobject]@{ $Field = '12.5' }
            [pscustomobject]@{ $Field = 'not-a-date' }
            [pscustomobject]@{ $Field = @('2026-01-15') }
        )
        $page = [pscustomobject]@{ RecordCount = $records.Count; Records = $records }
        $summary = $page | Get-PurviewAuditSearchSummary
        $summary.EarliestCreationTime | Should -BeNullOrEmpty
        $summary.LatestCreationTime | Should -BeNullOrEmpty
        $page.Records += [pscustomobject]@{ $Field = '2026-03-15T11:00:00+01:00' }
        $page.Records += [pscustomobject]@{ CreatedTimeUtc = 'bad'; CreationTime = '2026-03-16'; CreationDate = '2026-03-17' }
        $page.RecordCount = $page.Records.Count
        $summary = $page | Get-PurviewAuditSearchSummary
        $summary.EarliestCreationTime.ToString('o') | Should -Be '2026-03-15T10:00:00.0000000Z'
        $summary.LatestCreationTime.ToString('o') | Should -Be '2026-03-16T00:00:00.0000000Z'
    }

    It 'distinguishes invalid audit counters from absent counters and preserves valid records' {
        $fixture.GetAuditLogSearch = [pscustomobject]@{
            pageResult = @([pscustomobject]@{ jobId = 'one' })
            totalCount = '2147483648'; pageNumber = @(1); totalPages = '3.5'
            pageSize = $true; currentPageResultCount = 'bad'; resultIndexOffset = 2.5
        }
        $page = Get-PurviewAuditSearchResult
        $page.RecordCount | Should -Be 1
        foreach ($field in 'TotalCount', 'PageNumber', 'TotalPages', 'PageSize', 'CurrentPageResultCount', 'ResultIndexOffset') {
            $page.$field | Should -BeNullOrEmpty
        }
        $fixture.GetAuditLogSearch = [pscustomobject]@{
            pageResult = $page.Records; totalCount = '12'; pageNumber = [long]2
            currentPageResultCount = $null; resultIndexOffset = $null
        }
        $page = Get-PurviewAuditSearchResult
        $page.TotalCount | Should -BeOfType ([int])
        $page.TotalCount | Should -Be 12
        $page.PageNumber | Should -Be 2
        $page.CurrentPageResultCount | Should -Be 1
        $page.ResultIndexOffset | Should -Be 0
        $page.PageSize | Should -Be 0
    }

    It 'requires affirmative provisioning flags for account eligibility' {
        $fixture.GetPurviewAccountProvisioningStatus = [pscustomobject]@{
            isEligibleForUpgrade = 'false'; isEligibleForReconcile = 'no'
            isEligibleForManualReconcile = @($true); isEligibleForAutoReconcile = 1
            isEligibleForAzureAccountCreation = 'true'
        }
        $account = Get-PurviewAccount
        $account.EligibleForUpgrade | Should -BeFalse
        $account.EligibleForReconcile | Should -BeFalse
        $account.EligibleForManualReconcile | Should -BeFalse
        $account.EligibleForAutoReconcile | Should -BeFalse
        $account.EligibleForFreeTier | Should -BeFalse
        $account.EligibleForAzureAccountCreation | Should -BeTrue
    }

    It 'filters restricted administrative units and rejects partial deletion dates' {
        $fixture.GetPurviewAdministrativeUnit = [pscustomobject]@{ value = @(
            [pscustomobject]@{ id = 'a'; isMemberManagementRestricted = @($true); deletedDateTime = '01/15' }
            [pscustomobject]@{ id = 'b'; isMemberManagementRestricted = 'true'; deletedDateTime = '2026-01-15' }
        ) }
        $units = Get-PurviewAdministrativeUnit
        $units[0].DeletedDateTime | Should -BeNullOrEmpty
        $units[0].IsMemberManagementRestricted | Should -BeFalse
        $units[1].DeletedDateTime.Kind | Should -Be 'Utc'
        (Get-PurviewAdministrativeUnit -RestrictedOnly).Id | Should -BeExactly 'b'
    }

    It 'defaults malformed and missing OCR flags to false' {
        $fixture.GetPurviewOcrConfiguration = [pscustomobject]@{
            ResultData = @([pscustomobject]@{ Enabled = 'false'; IsOcrUsageBlocked = @('true') })
        }
        $setting = Get-PurviewOcrSetting
        $setting.IsEnabled | Should -BeFalse
        $setting.IsUsageBlocked | Should -BeFalse
        $fixture.GetPurviewOcrConfiguration.ResultData = @([pscustomobject]@{ Enabled = 'true' })
        $setting = Get-PurviewOcrSetting
        $setting.IsEnabled | Should -BeTrue
        $setting.IsUsageBlocked | Should -BeFalse
    }
}
