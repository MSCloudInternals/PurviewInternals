[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester consumes the discovery variables as test data.')]
param()

Describe 'Exchange mail-flow connectors and remote domains' {
    BeforeDiscovery {
        $resources = @(
            @{
                Resource = 'InboundConnector'; Page = 'Connectors'; Path = '/mailflow/connectors'
                Create = @{ ConnectorType = 'Partner' }
                Fields = @{
                    Enabled = $false; SenderDomains = @('example.org'); SenderIPAddresses = @('192.0.2.1', '192.0.2.2')
                    TlsSenderCertificateName = 'mail.example.org'; RequireTls = $true
                    RestrictDomainsToIPAddresses = $false; RestrictDomainsToCertificate = $true; Comment = ''
                }
            }
            @{
                Resource = 'OutboundConnector'; Page = 'Connectors'; Path = '/mailflow/connectors'
                Create = @{ ConnectorType = 'OnPremises' }
                Fields = @{
                    Enabled = $true; RecipientDomains = @('example.org'); SmartHosts = @('mx.example.org')
                    UseMXRecord = $false; TlsSettings = 'DomainValidation'; TlsDomain = 'example.org'
                    IsTransportRuleScoped = $false; RouteAllMessagesViaOnPremises = $true; Comment = 'test'
                }
            }
            @{
                Resource = 'RemoteDomain'; Page = 'RemoteDomains'; Path = '/mailflow/remotedomains'
                Create = @{ DomainName = 'example.org' }
                Fields = @{
                    AllowedOOFType = 'External'; AutoReplyEnabled = $true; AutoForwardEnabled = $false
                    DeliveryReportEnabled = $false; NDREnabled = $true; MeetingForwardNotificationEnabled = $false
                    TNEFEnabled = $null
                }
            }
        )
        $operations = foreach ($item in $resources) {
            foreach ($action in 'New', 'Set', 'Remove') {
                $item + @{ Verb = $action; Command = "$action-Purview$($item.Resource)"; Backend = "$action-$($item.Resource)" }
            }
        }
        $targeted = $operations.Where({ $_.Verb -ne 'New' })
        $readbacks = $operations.Where({ $_.Verb -ne 'Remove' })
    }

    BeforeEach {
        $getter = "Get-Purview$Resource"
        $updateArgs = if ($Verb -eq 'Set') { $Fields.Clone() } else { @{} }
        $writeArgs = if ($Verb -eq 'New') {
            $creation = $Create + @{ Name = 'Pilot' }
            if ($Resource -ne 'RemoteDomain') { $creation += $Fields }
            $creation
        }
        else { $updateArgs + @{ Identity = 'Pilot' } }
        $fixture = @{
            WriteReply = '{"value":[]}'
            DefaultRead = '[]'
            DriftCommand = ''
            Connection = [pscustomobject]@{ TenantId = 'active-tenant' }
            Requests = [System.Collections.Generic.List[object]]::new()
        }
        InModuleScope PurviewInternals -Parameters @{ Connection = $fixture.Connection } {
            $script:wave19Connection = @{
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
            $script:purviewPortalSession = $script:wave19Connection.Session
            $script:purviewPortalConnection = $script:wave19Connection.Connection
            $script:purviewPortalHeaders = $script:wave19Connection.Headers
            Remove-Variable wave19Connection -Scope Script
        }
    }

    It '<Command> previews locally and sends the exact Exchange payload on approval' -ForEach $operations {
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
        $request.Page | Should -BeExactly $Page
        $request.Referer | Should -BeExactly "https://purview.microsoft.com$Path"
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

    It '<Command> detects tenant drift after dispatch' -ForEach $operations {
        $fixture.DriftCommand = $Backend
        { & $Command @writeArgs -TenantId selected -Confirm:$false } | Should -Throw '*connection changed*'
        $fixture.Requests.Count | Should -Be 1
    }

    It '<Command> blocks reserved additional parameters' -ForEach $operations {
        foreach ($key in 'Identity', 'Name', 'Confirm', 'TenantId', 'Raw', 'PassThru', 'ExchangeObjectId', 'ExcludeServiceTypeHeader', 'AdditionalHeaders') {
            { & $Command @writeArgs -AdditionalParameters @{ Keys = 'shadow'; $key = 'bad' } -Confirm:$false } |
                Should -Throw '*reserved parameter*'
        }
        $fixture.Requests.Count | Should -Be 0
    }

    It '<Command> returns validated Raw envelopes and arrays without a read' -ForEach $operations {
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

    It '<Command> rejects malformed acknowledgements even without PassThru' -ForEach $operations {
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

    It '<Command> verifies a unique record on the same tenant and Exchange route' -ForEach $readbacks {
        { & $Command @writeArgs -Raw -PassThru } | Should -Throw '*-Raw*'
        $fixture.DefaultRead = '{"value":[{"Name":"Pilot","ExchangeObjectId":"one"},{"Name":"Other"}]}'
        (& $Command @writeArgs -TenantId selected -PassThru).ExchangeObjectId | Should -Be one
        $fixture.Requests.Count | Should -Be 2
        $read = $fixture.Requests[1]
        $read.Command | Should -BeExactly "Get-$Resource"
        $read.Uri.AbsolutePath | Should -Match '/selected/InvokeCommand$'
        $read.Page | Should -BeExactly $Page
        $read.Referer | Should -BeExactly "https://purview.microsoft.com$Path"
        $read.ServiceType | Should -BeNullOrEmpty
        $read.SessionServiceType | Should -BeNullOrEmpty
        $fixture.WriteReply = '{"Name":"Pilot","ExchangeObjectId":"different"}'
        { & $Command @writeArgs -PassThru } | Should -Throw '*could not confirm*'
        $fixture.Requests.Count | Should -Be 6
    }

    It '<Command> resolves assigned identifiers ahead of display names' -ForEach $targeted {
        $fixture.DefaultRead = '[{"Identity":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","ExchangeObjectId":"first"},{"Name":"Two","Guid":"second"},{"Name":"Three","ImmutableId":"third"}]'
        & $getter | & $Command @updateArgs -Confirm:$false
        $fixture.Requests.Count | Should -Be 4
        $fixture.Requests[1].Parameters.Identity | Should -BeExactly first
        $fixture.Requests[2].Parameters.Identity | Should -BeExactly second
        $fixture.Requests[3].Parameters.Identity | Should -BeExactly third
    }

    It '<Command> validates the entire collection before filtering or dispatch' -ForEach $targeted {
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
            { & $getter -Name Pilot | & $Command @updateArgs -Confirm:$false } | Should -Throw
            { (ConvertFrom-Json $reply) | & $Command @updateArgs -Confirm:$false } | Should -Throw
        }
        $fixture.Requests.Where({ $_.Command -notlike 'Get-*' }).Count | Should -Be 0
    }

    It '<Command> only accepts assigned evidence for GUID filters and explicit GUID writes' -ForEach $targeted {
        $id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
        $fixture.DefaultRead = '[{"Name":"' + $id + '","Identity":"' + $id + '","Guid":"other"},{"Name":"Pilot","ExchangeObjectId":"' + $id + '"}]'
        & $getter -Identity $id | & $Command @updateArgs -Confirm:$false
        $fixture.Requests.Count | Should -Be 2
        $fixture.Requests[1].Parameters.Identity | Should -BeExactly $id
        $fixture.WriteReply = '{"Name":"' + $id + '","Identity":"' + $id + '","Guid":"other"}'
        { & $Command @updateArgs -Identity $id -Confirm:$false } | Should -Throw '*acknowledgement*'
    }

    It '<Command> stops on a contradictory first acknowledgement' -ForEach $targeted {
        $fixture.DefaultRead = '[{"Name":"Pilot","ExchangeObjectId":"first"},{"Name":"Two","Guid":"second"}]'
        $fixture.WriteReply = '{"Name":"Pilot","ExchangeObjectId":"other"}'
        { & $getter | & $Command @updateArgs -Confirm:$false } | Should -Throw '*acknowledgement*'
        $fixture.Requests.Count | Should -Be 2
    }

    It 'Set-Purview<Resource> requires a change and verifies a rename by assigned identity' -ForEach $operations.Where({ $_.Verb -eq 'Set' }) {
        { & $Command -Identity Pilot -AdditionalParameters @{} } | Should -Throw '*at least one update*'
        { & $Command -Identity "bad`nname" -Name Other } | Should -Throw
        { & $Command -Identity Pilot -Name "bad`rname" } | Should -Throw
        $fixture.Requests.Count | Should -Be 0
        & $Command -Identity Pilot -AdditionalParameters @{ Extra = $false }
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

Describe 'Mail-flow wave safe getter projections' {
    BeforeEach {
        Mock Get-PurviewPageHeader { @{} } -ModuleName PurviewInternals
        Mock Invoke-PurviewRegisteredRoute {
            $fixture.Response
        } -ModuleName PurviewInternals
        $fixture = @{}
    }

    It 'projects <Stamp> consistently across segment, application and communication dates' -ForEach @(
        @{ Stamp = '13:37'; Expected = $null }
        @{ Stamp = '12.5'; Expected = $null }
        @{ Stamp = '01/15'; Expected = $null }
        @{ Stamp = '01/15/26 10:20:30'; Expected = $null }
        @{ Stamp = '2026-01'; Expected = $null }
        @{ Stamp = '2026-02-29'; Expected = $null }
        @{ Stamp = '2026-01-15'; Expected = '2026-01-15T00:00:00.0000000Z' }
        @{ Stamp = '2026-01-15T10:20:30.123Z'; Expected = '2026-01-15T10:20:30.1230000Z' }
        @{ Stamp = '2026-01-15T10:20:30+02:00'; Expected = '2026-01-15T08:20:30.0000000Z' }
        @{ Stamp = '01/15/2026 10:20:30'; Expected = '2026-01-15T10:20:30.0000000Z' }
        @{ Stamp = '2026/01/15 10:20:30'; Expected = '2026-01-15T10:20:30.0000000Z' }
        @{ Stamp = 'Thu, 15 Jan 2026 10:20:30 GMT'; Expected = '2026-01-15T10:20:30.0000000Z' }
    ) {
        $record = [pscustomobject]@{
            CreatedDateTime = $Stamp
            LastModifiedDateTime = $Stamp
            CreationTime = $Stamp
            StartTime = $Stamp
            EndTime = $Stamp
        }
        $fixture.Response = @{ ResultData = @($record) }
        $segment = Get-PurviewInformationBarrierSegment
        $application = Get-PurviewInformationBarrierPolicyApplication
        $fixture.Response = $record
        $setting = Get-PurviewCommunicationComplianceSetting -SettingType Privacy

        foreach ($date in @(
            $segment.CreatedDateTime, $segment.LastModifiedDateTime,
            $application.CreationTime, $application.StartTime, $application.EndTime,
            $setting.CreatedDateTime, $setting.LastModifiedDateTime
        )) {
            if ($null -eq $Expected) {
                $date | Should -Be $null
            }
            else {
                $date.ToString('o') | Should -BeExactly $Expected
            }
        }
    }

    It 'rejects invalid dates and out-of-range or structured segment counts while preserving good records' {
        $fixture.Response = @{ ResultData = @(
            [pscustomobject]@{ Name = 'Bad'; CreatedDateTime = 'bad'; ModificationTime = @('2025-01-01'); Priority = '2147483648'; MembersCount = @(1) }
            [pscustomobject]@{ Name = 'Good'; CreationTimeUtc = '2025-02-01T05:00:00+05:00'; Priority = '0'; MembersCount = 42L }
        ) }
        $rows = @(Get-PurviewInformationBarrierSegment)
        $rows.Count | Should -Be 2
        foreach ($field in 'CreatedDateTime', 'LastModifiedDateTime', 'Priority', 'MembersCount') {
            $rows[0].$field | Should -BeNullOrEmpty
        }
        $rows[0].Raw.Priority | Should -Be '2147483648'
        $rows[1].CreatedDateTime.Kind | Should -Be Utc
        $rows[1].CreatedDateTime.Hour | Should -Be 0
        $rows[1].Priority | Should -Be 0
        $rows[1].MembersCount | Should -BeOfType int
    }

    It 'converts application date aliases and leaves malformed times null' {
        $fixture.Response = @{ ResultData = @([pscustomobject]@{
            CreationTime = 'invalid'; StartTimeUtc = @('2025-01-01'); CompletedTimeUtc = '2025-02-01T00:00:00Z'
        }) }
        $row = Get-PurviewInformationBarrierPolicyApplication
        $row.CreationTime | Should -BeNullOrEmpty
        $row.StartTime | Should -BeNullOrEmpty
        $row.EndTime.Kind | Should -Be Utc
    }

    It 'preserves communication settings alongside invalid timestamps' {
        $fixture.Response = [pscustomobject]@{ Value = 'true'; CreatedDateTime = 'invalid'; LastModifiedDateTime = @{ malformed = 1 } }
        $row = Get-PurviewCommunicationComplianceSetting -SettingType Privacy
        $row.CreatedDateTime | Should -BeNullOrEmpty
        $row.LastModifiedDateTime | Should -BeNullOrEmpty
        $row.ParsedValue | Should -BeTrue
        $row.Raw.CreatedDateTime | Should -Be invalid
    }

    It 'distinguishes invalid analytics flags from false' {
        $record = [pscustomobject]@{ TenantSettings = '{"IsRiskSpotlightingAnalyticsEnabled":"bad"}' }
        $fixture.Response = @{ ResultData = @($record) }
        (Get-PurviewInformationBarrierAnalyticsSetting).RiskSpotlightingAnalyticsEnabled | Should -BeNullOrEmpty
        $record.TenantSettings = '{"IsRiskSpotlightingAnalyticsEnabled":"false"}'
        (Get-PurviewInformationBarrierAnalyticsSetting).RiskSpotlightingAnalyticsEnabled | Should -BeFalse
    }
}
