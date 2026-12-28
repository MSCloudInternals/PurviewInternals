[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester consumes the discovery variables as test data.')]
param()

Describe 'Sensitivity and retention CRUD' {
    BeforeDiscovery {
        $resources = @(
            @{
                Noun = 'SensitivityLabel'; BackendNoun = 'Label'; IdField = 'LabelId'
                Page = 'informationprotectionlabels@mip'; Path = '/informationprotection/labels'
                NewFields = @{
                    DisplayName = 'Pilot label'; Tooltip = 'Use for pilot'; Comment = ''; ParentId = 'Parent'
                    Priority = 0; ContentType = @('File', 'Email'); LocaleSettings = '[]'
                    AdvancedSettings = @{ Color = 'blue' }
                }
                SetFields = @{
                    DisplayName = 'Updated'; Tooltip = ''; Comment = ''; Priority = 0
                    ContentType = @('File'); LocaleSettings = '[]'; AdvancedSettings = @{ Color = 'red' }
                }
            }
            @{
                Noun = 'SensitivityLabelPolicy'; BackendNoun = 'LabelPolicy'; IdField = 'PolicyId'
                Page = 'informationprotectionlabelpolicies@mip'; Path = '/informationprotection/labelpolicies'
                NewFields = @{
                    Labels = @('Pilot label'); ExchangeLocation = @('All'); ModernGroupLocation = @('Pilot group')
                    Comment = ''; Settings = @('mandatory=true')
                }
                SetFields = @{
                    AddLabels = @('Pilot label'); RemoveLabels = @('Old label'); Comment = ''; Settings = @()
                }
            }
            @{
                Noun = 'RetentionLabel'; BackendNoun = 'ComplianceTag'; IdField = 'TagId'
                Page = 'datalifecyclemanagementlabels@mip'; Path = '/datalifecyclemanagement/microsoft365/labels'
                NewFields = @{
                    Comment = ''; Notes = 'Label notes'; RetentionDuration = 30
                    RetentionAction = 'KeepAndDelete'; RetentionType = 'CreationAgeInDays'; IsRecordLabel = $false
                }
                SetFields = @{ Comment = ''; Notes = ''; RetentionDuration = 'Unlimited'; RetentionAction = 'Keep' }
            }
            @{
                Noun = 'RetentionPolicy'; BackendNoun = 'RetentionCompliancePolicy'; IdField = 'PolicyId'
                Page = 'datalifecyclemanagementretentionpolicies@mip'
                Path = '/datalifecyclemanagement/microsoft365/retentionpolicies'
                NewFields = @{
                    Comment = ''; Enabled = $false; ExchangeLocation = @('All'); SharePointLocation = @('Site')
                    OneDriveLocation = @('OneDrive'); ModernGroupLocation = @('Group'); AdaptiveScopeLocation = @('Scope')
                }
                SetFields = @{
                    Comment = ''; Enabled = $false; AddExchangeLocation = @('New mailbox')
                    RemoveExchangeLocation = @('Old mailbox'); AddSharePointLocation = @('New site')
                    RemoveSharePointLocation = @('Old site'); AddOneDriveLocation = @('New OneDrive')
                    RemoveOneDriveLocation = @('Old OneDrive')
                }
                RemoveFields = @{ ForceDeletion = $true }
            }
            @{
                Noun = 'RetentionRule'; BackendNoun = 'RetentionComplianceRule'; IdField = 'RuleId'
                Page = 'datalifecyclemanagementretentionpolicies@mip'
                Path = '/datalifecyclemanagement/microsoft365/retentionpolicies'
                NewFields = @{
                    Policy = 'Pilot policy'; Comment = ''; RetentionDuration = 'Unlimited'
                    RetentionComplianceAction = 'Keep'; ExpirationDateOption = 'ModificationAgeInDays'
                    PublishComplianceTag = 'Pilot label'; Disabled = $false
                }
                SetFields = @{ Comment = ''; RetentionDuration = '60'; RetentionComplianceAction = 'KeepAndDelete'; Disabled = $false }
            }
        )
        $operations = @(
            foreach ($resource in $resources) {
                foreach ($verb in 'New', 'Set', 'Remove') {
                    @{
                        Command = "$verb-Purview$($resource.Noun)"
                        Backend = "$verb-$($resource.BackendNoun)"
                        Read = if ($verb -ne 'Remove') { "Get-$($resource.BackendNoun)" }
                        Page = $resource.Page
                        Path = $resource.Path
                        IdField = $resource.IdField
                        Fields = $resource["${verb}Fields"] ?? @{}
                    }
                }
            }
        )
        $creates = $operations.Where({ $_.Command -like 'New-*' })
        $updates = $operations.Where({ $_.Command -like 'Set-*' })
        $inputCommands = $operations.Where({ $_.Command -notlike 'New-*' })
        $readbackCommands = $operations.Where({ $_.Read })
        $pipelineChanges = foreach ($operation in $inputCommands) {
            foreach ($change in 'revision', 'epoch', 'tenant') {
                $operation + @{ Change = $change }
            }
        }
    }

    BeforeEach {
        InModuleScope PurviewInternals {
            $script:sensitivityRetentionConnection = @{
                Session = $script:purviewPortalSession
                Connection = $script:purviewPortalConnection
                Headers = $script:purviewPortalHeaders
                Epoch = $script:purviewDisconnectEpoch
                Revision = $script:purviewConnectionRevision
            }
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'fake%3Atoken', '/', 'purview.microsoft.com'))
            $script:purviewPortalConnection = [pscustomobject]@{ TenantId = 'offline-tenant' }
            $script:purviewPortalHeaders = @{}
            $script:purviewDisconnectEpoch = [object]::new()
            $script:purviewConnectionRevision = [object]::new()
        }
        Mock Test-PurviewConnectionRefreshRequired { $false } -ModuleName PurviewInternals
        Mock Start-Sleep {} -ModuleName PurviewInternals
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
        } -ModuleName PurviewInternals

        if ($Command) {
            $identityParameter = if ($Command -like 'New-*') { 'Name' } else { 'Identity' }
            $arguments = $Fields.Clone()
            $arguments[$identityParameter] = 'Pilot'
        }
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:sensitivityRetentionConnection.Session
            $script:purviewPortalConnection = $script:sensitivityRetentionConnection.Connection
            $script:purviewPortalHeaders = $script:sensitivityRetentionConnection.Headers
            $script:purviewDisconnectEpoch = $script:sensitivityRetentionConnection.Epoch
            $script:purviewConnectionRevision = $script:sensitivityRetentionConnection.Revision
            Remove-Variable sensitivityRetentionConnection -Scope Script
        }
    }

    It '<Command> sends exactly the mapped parameters and Ucc headers' -ForEach $operations {
        $expected = $Fields.Clone()
        if ($Command -eq 'Remove-PurviewRetentionPolicy') {
            $expected.ForceDeletion = $true
        }
        if ($Command -eq 'New-PurviewRetentionLabel') {
            $expected.RetentionDuration = '30'
        }
        $expected[$identityParameter] = 'Pilot'
        if ($Read) {
            $arguments.AdditionalParameters = @{ ExtraOption = @{ Enabled = $false } }
            $expected.ExtraOption = @{ Enabled = $false }
        }

        @(& $Command @arguments -TenantId 'offline-override' -Confirm:$false).Count | Should -Be 0

        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
            $sent.CmdletName | Should -BeExactly $Backend
            $sent.Parameters.psbase.Count | Should -Be $expected.Count
            foreach ($key in $expected.Keys) {
                $sent.Parameters.Contains($key) | Should -BeTrue
                $actualJson = ConvertTo-Json -InputObject $sent.Parameters[$key] -Compress -Depth 5
                $expectedJson = ConvertTo-Json -InputObject $expected[$key] -Compress -Depth 5
                $actualJson | Should -BeExactly $expectedJson
            }
            $Method -eq 'Post' -and $MaximumRedirection -eq 0 -and
                $Uri -eq 'https://purview.microsoft.com/apiproxy/admin/Beta/offline-override/InvokeCommand' -and
                $Headers['x-tid'] -eq 'offline-override' -and
                $Headers['x-servicetype'] -eq 'Ucc' -and
                $Headers['x-clientpkgversion'] -eq '1.1.722.14' -and
                $Headers['x-clientpage'] -eq $Page -and
                $Headers['Referer'] -eq "https://purview.microsoft.com$Path"
        }
    }

    It '<Command> previews without issuing a service request' -ForEach $operations {
        if ($Read) {
            $arguments.PassThru = $true
        }
        @(& $Command @arguments -WhatIf).Count | Should -Be 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
        Should -Invoke Test-PurviewConnectionRefreshRequired -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> resolves each piped record independently and falls back from a blank identity' -ForEach $inputCommands {
        $records = @(
            [pscustomobject]@{ Identity = 'first'; Guid = 'unused' }
            @{ Keys = 'shadow'; Identity = $null; Guid = 'second'; Name = 'unused' }
            [pscustomobject]@{ Identity = ' '; $IdField = 'third'; Name = 'unused' }
            [pscustomobject]@{ Identity = [guid]::Empty; ExchangeObjectId = 'fourth'; Name = 'unused' }
        )
        $records | & $Command @Fields -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
        foreach ($identity in 'first', 'second', 'third', 'fourth') {
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                (ConvertFrom-Json -InputObject $Body).CmdletInput.Parameters.Identity -eq $identity
            }
        }
    }

    It '<Command> accepts named InputObject and pure envelopes' -ForEach $inputCommands {
        & $Command @Fields -InputObject @{ ResultData = @(@{ Guid = 'first' }); ResultStatus = 'Success' } -Confirm:$false
        & $Command @Fields -InputObject ([pscustomobject]@{ value = @([pscustomobject]@{ DisplayName = 'second' }) }) -Confirm:$false
        & $Command @Fields -InputObject @{ Name = 'third' } -Confirm:$false
        & $Command @Fields -InputObject @{ value = @() } -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 3
    }

    It '<Command> rejects bare collections or ambiguous or malformed envelopes before any dispatch' -ForEach $inputCommands {
        $bare = @(@{ Identity = 'first' }, @{ Identity = 'second' })
        { & $Command @Fields -InputObject $bare -Confirm:$false } | Should -Throw '*single compliance record*'
        { & $Command @Fields -InputObject @{ value = $bare; ScopeId = $null } -Confirm:$false } | Should -Throw '*Ambiguous*'
        { & $Command @Fields -InputObject @{ value = $bare; ResultData = @() } -Confirm:$false } | Should -Throw '*Ambiguous*'
        { & $Command @Fields -InputObject @{ value = @($bare[0], @{ Other = 'unknown' }) } -Confirm:$false } | Should -Throw '*without an identity*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> uses the native dictionary keys to reject an ambiguous envelope' -ForEach $inputCommands {
        $envelope = @{ Keys = 'x'; Name = 'Outer'; value = @(@{ Name = 'Inner' }) }
        { & $Command @Fields -InputObject $envelope -Confirm:$false } | Should -Throw '*Ambiguous compliance input*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> blocks the next pipeline item after a connection <Change> change' -ForEach $pipelineChanges {
        InModuleScope PurviewInternals { $script:purviewPortalConnection.TenantId = 'first' }
        $expectedError = if ($Change -eq 'epoch') { '*connection was disconnected*' } else { '*connection changed*' }
        {
            & {
                [pscustomobject]@{ Name = 'first' }
                & (Get-Module PurviewInternals) {
                    param($ConnectionChange)
                    if ($ConnectionChange -eq 'epoch') {
                        $script:purviewDisconnectEpoch = [object]::new()
                    }
                    elseif ($ConnectionChange -eq 'tenant') {
                        $script:purviewPortalConnection.TenantId = 'second'
                    }
                    else {
                        $script:purviewConnectionRevision = [object]::new()
                    }
                } $Change
                [pscustomobject]@{ Name = 'second' }
            } | & $Command @Fields -Confirm:$false
        } | Should -Throw $expectedError
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $sent.CmdletName -eq $Backend -and $sent.Parameters.Identity -eq 'first' -and
                $Headers['x-tid'] -eq 'first'
        }
    }

    It '<Command> rejects no-op updates' -ForEach $updates {
        { & $Command -Identity 'Pilot' -Confirm:$false } | Should -Throw '*at least one update parameter*'
        { & $Command -Identity 'Pilot' -AdditionalParameters @{} -Confirm:$false } | Should -Throw '*at least one update parameter*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> uses the native parameter count when Count is a service parameter' -ForEach $updates {
        & $Command -Identity Pilot -AdditionalParameters @{ Count = 0 } -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
            $sent.CmdletName -eq $Backend -and $sent.Parameters.Contains('Count') -and $sent.Parameters['Count'] -eq 0
        }
    }

    It '<Command> reserves Name regardless of casing' -ForEach $updates {
        foreach ($nameKey in 'Name', 'nAME') {
            { & $Command @arguments -AdditionalParameters @{ $nameKey = 'Another name' } -Confirm:$false } |
                Should -Throw '*duplicate or reserved*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> redacts nested HTTP 200 text errors' -ForEach $operations {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'text/plain' }
                Content = '{"ResultData":[{"ResultStatus":"Failed","ErrorData":{"ErrorMessage":"sensitive-request-data"}}]}'
            }
        } -ModuleName PurviewInternals
        if ($Read) {
            $arguments.PassThru = $true
        }
        $caught = try { & $Command @arguments -Confirm:$false } catch { $_ }
        $caught.Exception.Message | Should -BeExactly "Purview reported that $Backend failed."
        $caught.ToString() | Should -Not -Match 'sensitive-request-data'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It '<Command> ignores placeholder IDs and retries a miss and transient HTTP error before returning a verified record' -ForEach $readbackCommands {
        $readCalls = [System.Collections.Generic.List[string]]::new()
        Mock Invoke-WebRequest {
            $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $status = 200
            $content = if ($sent.CmdletName -eq $Backend) {
                '{"value":[{"Guid":"00000000-0000-0000-0000-000000000000"}]}'
            }
            else {
                $readCalls.Add($sent.CmdletName)
                switch ($readCalls.Count) {
                    1 { '{"value":[{"Name":"Other","Guid":"00000000-0000-0000-0000-000000000000"}]}' }
                    2 { $status = 503; '{}' }
                    3 { '{"ResultData":[{"Name":"Pilot","Comment":"","Enabled":false,"ExchangeLocation":["New mailbox"],"SharePointLocation":["New site"],"OneDriveLocation":["New OneDrive"],"Guid":"11111111-1111-1111-1111-111111111111"}]}' }
                }
            }
            @{ StatusCode = $status; Headers = @{ 'Content-Type' = 'application/json' }; Content = $content }
        } -ModuleName PurviewInternals

        $output = @(& $Command @arguments -PassThru -Confirm:$false)
        $output.Count | Should -Be 1
        $output[0].Guid | Should -Be '11111111-1111-1111-1111-111111111111'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 3 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $sent.CmdletName -eq $Read -and $sent.Parameters.Identity -eq 'Pilot' -and $Headers['x-servicetype'] -eq 'Ucc'
        }
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter { $Milliseconds -eq 1500 }
    }

    It '<Command> stops after three misses with one write' -ForEach $readbackCommands {
        { & $Command @arguments -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Backend
        }
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Exactly -Times 2
    }

    It '<Command> verifies stable identifiers by field after a stale readback' -ForEach $readbackCommands {
        $assigned = '11111111-1111-1111-1111-111111111111'
        $secondary = '22222222-2222-2222-2222-222222222222'
        $readCalls = [System.Collections.Generic.List[string]]::new()
        Mock Invoke-WebRequest {
            $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $record = if ($sent.CmdletName -eq $Backend) {
                @{ $IdField = $assigned; ExchangeObjectId = $secondary }
            }
            else {
                $readCalls.Add($sent.CmdletName)
                if ($readCalls.Count -eq 1) {
                    @{ Name = 'Pilot'; $IdField = $secondary; ExchangeObjectId = $assigned }
                }
                else {
                    @{ Name = 'Pilot'; $IdField = $assigned; ExchangeObjectId = $secondary }
                }
            }
            $record.Comment = ''
            $record.Enabled = $false
            $record.ExchangeLocation = @('New mailbox')
            $record.SharePointLocation = @('New site')
            $record.OneDriveLocation = @('New OneDrive')
            $record.ErrorData = @{ ErrorMessage = $null; ExceptionName = $null }
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @{ value = @($record) } -Depth 5
            }
        } -ModuleName PurviewInternals

        $result = @(& $Command @arguments -PassThru -Confirm:$false)
        $result.Count | Should -Be 1
        $result[0].$IdField | Should -Be $assigned
        $result[0].ExchangeObjectId | Should -Be $secondary
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 3
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'omits ForceDeletion when explicitly disabled' {
        Remove-PurviewRetentionPolicy -Identity Pilot -ForceDeletion:$false -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
            $sent.CmdletName -eq 'Remove-RetentionCompliancePolicy' -and -not $sent.Parameters.Contains('ForceDeletion')
        }
    }

    It '<Command> rejects same-name readback when a piped GUID field disagrees' -ForEach $updates {
        $assigned = '11111111-1111-1111-1111-111111111111'
        $oldExchangeId = '22222222-2222-2222-2222-222222222222'
        $conflict = '33333333-3333-3333-3333-333333333333'
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @{ value = @(
                    @{ Name = 'Pilot'; Guid = $conflict; ExchangeObjectId = $oldExchangeId }
                    @{ Name = 'Pilot'; Guid = $assigned; ExchangeObjectId = $conflict }
                ) } -Depth 5
            }
        } -ModuleName PurviewInternals -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Read
        }

        {
            [pscustomobject]@{ Identity = 'Pilot'; Guid = $assigned; ExchangeObjectId = $oldExchangeId } |
                & $Command @Fields -PassThru -Confirm:$false
        } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
        $expectedTarget = if ($Command -eq 'Set-PurviewRetentionRule') { $assigned } else { 'Pilot' }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $sent.CmdletName -eq $Backend -and $sent.Parameters.Identity -ceq $expectedTarget
        }
    }

    It '<Command> requires the canonical name when the write provides no assigned GUID' -ForEach $creates {
        Mock Invoke-WebRequest {
            $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $record = if ($sent.CmdletName -eq $Backend) {
                @{ $IdField = 'unassigned' }
            }
            else {
                @{ Name = 'Different'; DisplayName = 'Pilot'; Identity = 'Pilot'; $IdField = 'unassigned' }
            }
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @{ value = @($record) } -Depth 5
            }
        } -ModuleName PurviewInternals

        { & $Command @arguments -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
    }

    It 'rejects a retention rule with conflicting <OwnershipField> despite matching its rule GUID' -ForEach @(
        @{ OwnershipField = 'Policy'; OwnershipValue = 'Different' }
        @{ OwnershipField = 'PolicyId'; OwnershipValue = '33333333-3333-3333-3333-333333333333' }
        @{ OwnershipField = 'PolicyGuid'; OwnershipValue = '33333333-3333-3333-3333-333333333333' }
    ) {
        Mock Invoke-WebRequest {
            $record = @{
                Name = 'Pilot'; RuleId = '11111111-1111-1111-1111-111111111111'
                Policy = 'Requested'; PolicyId = '22222222-2222-2222-2222-222222222222'
            }
            if ((ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'Get-RetentionComplianceRule') {
                $record[$OwnershipField] = $OwnershipValue
            }
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @{ value = @($record) } -Depth 5
            }
        } -ModuleName PurviewInternals

        { New-PurviewRetentionRule -Name Pilot -Policy Requested -PassThru -Confirm:$false } |
            Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
    }

    It 'corroborates write-side retention policy ownership from <PolicyField>' -ForEach @(
        @{ PolicyField = 'PolicyGuid'; WrittenOwner = '22222222-2222-2222-2222-222222222222'; ReadOwner = '33333333-3333-3333-3333-333333333333' }
        @{ PolicyField = 'Policy'; WrittenOwner = '22222222-2222-2222-2222-222222222222'; ReadOwner = '33333333-3333-3333-3333-333333333333' }
        @{ PolicyField = 'PolicyName'; WrittenOwner = 'Different'; ReadOwner = 'Requested' }
    ) {
        Mock Invoke-WebRequest {
            $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $record = @{ Name = 'Pilot'; RuleId = '11111111-1111-1111-1111-111111111111' }
            $record[$PolicyField] = if ($sent.CmdletName -eq 'New-RetentionComplianceRule') { $WrittenOwner } else { $ReadOwner }
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @{ value = @($record) } -Depth 5
            }
        } -ModuleName PurviewInternals

        { New-PurviewRetentionRule -Name Pilot -Policy Requested -PassThru -Confirm:$false } |
            Should -Throw '*could not confirm a unique record*'
        $requestCount = if ($PolicyField -eq 'PolicyName') { 1 } else { 4 }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times $requestCount
    }

    It 'rejects a different rule even when its <ParentField> matches the piped rule' -ForEach @(
        @{ ParentField = 'PolicyId' }
        @{ ParentField = 'PolicyGuid' }
    ) {
        Mock Invoke-WebRequest {
            $sent = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
            $records = if ($sent.CmdletName -eq 'Get-RetentionComplianceRule') {
                if ($sent.Contains('Parameters')) {
                    @{ Name = 'B'; $ParentField = '22222222-2222-2222-2222-222222222222'; RuleId = '33333333-3333-3333-3333-333333333333' }
                }
                else {
                    @{ Name = 'A'; RuleId = 'rule-A'; $ParentField = '22222222-2222-2222-2222-222222222222' }
                }
            }
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @{ value = @($records) } -Depth 5
            }
        } -ModuleName PurviewInternals

        { Get-PurviewRetentionRule -Identity A | Set-PurviewRetentionRule -Comment test -PassThru -Confirm:$false } |
            Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 5
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $sent.CmdletName -eq 'Set-RetentionComplianceRule' -and $sent.Parameters.Identity -ceq 'rule-A'
        }
    }

    It 'rejects a different parent when the readback rule GUID matches the input' {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"value":[{"Name":"A","RuleId":"11111111-1111-1111-1111-111111111111","PolicyGuid":"33333333-3333-3333-3333-333333333333"}]}'
            }
        } -ModuleName PurviewInternals -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'Get-RetentionComplianceRule'
        }
        {
            @{ Name = 'A'; RuleId = '11111111-1111-1111-1111-111111111111'; PolicyId = '22222222-2222-2222-2222-222222222222' } |
                Set-PurviewRetentionRule -Comment test -PassThru -Confirm:$false
        } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
    }

    It 'redacts a JSON-encoded Admin API failure during <Operation>' -ForEach @(
        @{ Operation = 'get'; ErrorCmdlet = 'Get-RetentionComplianceRule'; RequestCount = 1 }
        @{ Operation = 'raw get'; ErrorCmdlet = 'Get-RetentionComplianceRule'; RequestCount = 1 }
        @{ Operation = 'create'; ErrorCmdlet = 'New-RetentionComplianceRule'; RequestCount = 1 }
        @{ Operation = 'update'; ErrorCmdlet = 'Set-RetentionComplianceRule'; RequestCount = 1 }
        @{ Operation = 'remove'; ErrorCmdlet = 'Remove-RetentionComplianceRule'; RequestCount = 1 }
        @{ Operation = 'update readback'; ErrorCmdlet = 'Get-RetentionComplianceRule'; RequestCount = 2 }
    ) {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"value":[{"Name":"A","ResultData":"[{\"error\":\"RESPMARKER112\",\"ResultStatus\":\"Failed\"}]"}]}'
            }
        } -ModuleName PurviewInternals -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $ErrorCmdlet
        }

        $records = [System.Collections.Generic.List[object]]::new()
        $caught = try {
            & {
                switch ($Operation) {
                    'get' { Get-PurviewRetentionRule }
                    'raw get' { Get-PurviewRetentionRule -Raw }
                    'create' { New-PurviewRetentionRule -Name A -Policy Requested -Confirm:$false }
                    'update' { Set-PurviewRetentionRule -Identity A -Comment test -Confirm:$false }
                    'remove' { Remove-PurviewRetentionRule -Identity A -Confirm:$false }
                    'update readback' { Set-PurviewRetentionRule -Identity A -Comment test -PassThru -Confirm:$false }
                }
            } | ForEach-Object { $records.Add($_) }
        }
        catch { $_ }

        $expectedError = if ($Operation -eq 'update readback') {
            'Set-RetentionComplianceRule completed, but PassThru could not confirm a unique record.'
        }
        else {
            "Purview reported that $ErrorCmdlet failed."
        }
        $caught.Exception.Message | Should -BeExactly $expectedError
        ($global:Error | Out-String) | Should -Not -Match 'RESPMARKER112'
        $records.Count | Should -Be 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times $RequestCount
    }

    It 'accepts ownership corroborated by the request and write response' {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"value":[{"Name":"Pilot","PolicyName":"Requested","PolicyId":"22222222-2222-2222-2222-222222222222","ErrorData":{"ErrorMessage":null,"ExceptionName":null}}]}'
            }
        } -ModuleName PurviewInternals

        (New-PurviewRetentionRule -Name Pilot -Policy Requested -PassThru -Confirm:$false).Name | Should -BeExactly 'Pilot'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
    }

    It 'stops a readback retry when the active tenant changes during the delay' {
        Mock Start-Sleep {
            & (Get-Module PurviewInternals) { $script:purviewPortalConnection.TenantId = 'second' }
        } -ModuleName PurviewInternals

        { New-PurviewRetentionRule -Name Pilot -Policy Requested -PassThru -Confirm:$false } |
            Should -Throw '*connection changed*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'keeps an explicit tenant override across an in-place change in active tenant' {
        & {
            @{ Name = 'first' }
            & (Get-Module PurviewInternals) { $script:purviewPortalConnection.TenantId = 'second' }
            @{ Name = 'second' }
        } | Set-PurviewRetentionRule -Comment Updated -TenantId 'explicit' -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter {
            $Headers['x-tid'] -eq 'explicit' -and $Uri -like '*/explicit/InvokeCommand'
        }
    }

    It '<LabelCommand> validates the LocaleSettings JSON and its depth before dispatch' -ForEach @(
        @{ LabelCommand = 'New-PurviewSensitivityLabel'; LabelFields = @{ Name = 'Pilot'; DisplayName = 'Pilot' } }
        @{ LabelCommand = 'Set-PurviewSensitivityLabel'; LabelFields = @{ Identity = 'Pilot' } }
    ) {
        $deepJson = ('[' * 21) + '0' + (']' * 21)
        foreach ($locale in '{malformed', $deepJson) {
            { & $LabelCommand @LabelFields -LocaleSettings $locale -Confirm:$false } |
                Should -Throw '*requires valid JSON with a maximum depth of 20*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'redacts a scalar Admin API error in a write response' {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"value":[{"error":"WRITE-RESPMARKER"}]}'
            }
        } -ModuleName PurviewInternals

        $caught = try { Set-PurviewRetentionRule -Identity Pilot -Comment Updated -PassThru -Confirm:$false } catch { $_ }
        $caught.Exception.Message | Should -BeExactly 'Purview reported that Set-RetentionComplianceRule failed.'
        ($global:Error | Out-String) | Should -Not -Match 'WRITE-RESPMARKER'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    Context 'Get-PurviewRetentionRule' {
        BeforeEach {
            Mock Invoke-WebRequest {
                @{
                    StatusCode = 200
                    Headers = @{ 'Content-Type' = 'application/json' }
                    Content = '{"value":[{"Name":"Pilot","RuleId":"11111111-1111-1111-1111-111111111111","Policy":"Example","PolicyId":"22222222-2222-2222-2222-222222222222"},{"Name":"Pilot extra","Policy":"Example"},{"Name":"Other","Policy":"Example extra"}]}'
                }
            } -ModuleName PurviewInternals
        }

        It 'streams all rules from the retention policies Ucc route' {
            $result = @(Get-PurviewRetentionRule -TenantId 'offline-override' | ForEach-Object { $_.Name })
            ($result -join ',') | Should -BeExactly 'Pilot,Pilot extra,Other'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $sent = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
                $sent.CmdletName -eq 'Get-RetentionComplianceRule' -and -not $sent.Contains('Parameters') -and
                    $Uri -eq 'https://purview.microsoft.com/apiproxy/admin/Beta/offline-override/InvokeCommand' -and
                    $Headers['x-tid'] -eq 'offline-override' -and $Headers['x-servicetype'] -eq 'Ucc' -and
                    $Headers['x-clientpage'] -eq 'datalifecyclemanagementretentionpolicies@mip' -and
                    $Headers['Referer'] -eq 'https://purview.microsoft.com/datalifecyclemanagement/microsoft365/retentionpolicies' -and
                    $MaximumRedirection -eq 0
            }
        }

        It 'matches rule names and IDs exactly and case-insensitively' {
            @(Get-PurviewRetentionRule -Identity pilot).Count | Should -Be 1
            (Get-PurviewRetentionRule -Identity '11111111-1111-1111-1111-111111111111').Name | Should -Be 'Pilot'
            @(Get-PurviewRetentionRule -Identity 'Pilot*').Count | Should -Be 0
        }

        It 'matches policy names and IDs exactly and intersects both filters' {
            @((Get-PurviewRetentionRule -Policy example).Name) -join ',' | Should -BeExactly 'Pilot,Pilot extra'
            (Get-PurviewRetentionRule -Policy '22222222-2222-2222-2222-222222222222').Name | Should -Be 'Pilot'
            @(Get-PurviewRetentionRule -Policy 'Example*').Count | Should -Be 0
            (Get-PurviewRetentionRule -Policy Example -Identity Pilot).Name | Should -Be 'Pilot'
            @(Get-PurviewRetentionRule -Policy Example -Identity Other).Count | Should -Be 0
        }

        It 'removes only the exact numeric-looking rule name and policy in a destructive pipeline' {
            Mock Invoke-WebRequest {
                @{
                    StatusCode = 200
                    Headers = @{ 'Content-Type' = 'application/json' }
                    Content = '[{"Name":2,"Policy":"01"},{"Name":"02","Policy":1},{"Name":"02","Policy":[1,"Other"]},{"Name":"02","RuleId":"rule-02","Policy":["11111111-1111-1111-1111-111111111111","01"]}]'
                }
            } -ModuleName PurviewInternals -ParameterFilter {
                (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'Get-RetentionComplianceRule'
            }

            Get-PurviewRetentionRule -Identity '02' -Policy '01' | Remove-PurviewRetentionRule -Confirm:$false
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
                $sent.CmdletName -eq 'Remove-RetentionComplianceRule' -and $sent.Parameters.Identity -ceq 'rule-02'
            }
        }

        It 'preserves the top-level JSON <Shape> over the Admin API transport' -ForEach @(
            @{ Shape = 'empty array'; JsonBody = '[]'; RecordCount = 0; IsArray = $true }
            @{ Shape = 'singleton array'; JsonBody = '[{"Name":"A"}]'; RecordCount = 1; IsArray = $true }
            @{ Shape = 'record with scalar value'; JsonBody = '[{"Name":"A","value":42}]'; RecordCount = 1; IsArray = $true; RecordValue = 42 }
            @{ Shape = 'null'; JsonBody = 'null'; RecordCount = 0; IsArray = $false }
        ) {
            Mock Invoke-WebRequest {
                @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $JsonBody }
            } -ModuleName PurviewInternals

            $stream = @(Get-PurviewRetentionRule)
            $stream.Count | Should -Be $RecordCount
            $raw = Get-PurviewRetentionRule -Raw
            ($raw -is [array]) | Should -Be $IsArray
            if ($IsArray) {
                $raw.Count | Should -Be $RecordCount
            }
            else {
                $raw | Should -BeNullOrEmpty
            }
            if ($RecordCount) {
                $stream[0].Name | Should -BeExactly 'A'
                $raw[0].Name | Should -BeExactly 'A'
                $stream[0].value | Should -Be $RecordValue
                $raw[0].value | Should -Be $RecordValue
            }
        }

        It 'redacts a scalar Admin API error with Raw=<UseRaw>' -ForEach @(
            @{ UseRaw = $false }
            @{ UseRaw = $true }
        ) {
            Mock Invoke-WebRequest {
                @{
                    StatusCode = 200
                    Headers = @{ 'Content-Type' = 'application/json' }
                    Content = '[{"Name":"A"},{"ResultData":{"error":"READ-RESPMARKER"}}]'
                }
            } -ModuleName PurviewInternals
            $records = [System.Collections.Generic.List[object]]::new()
            $caught = try { Get-PurviewRetentionRule -Raw:$UseRaw | ForEach-Object { $records.Add($_) } } catch { $_ }
            $caught.Exception.Message | Should -BeExactly 'Purview reported that Get-RetentionComplianceRule failed.'
            ($global:Error | Out-String) | Should -Not -Match 'READ-RESPMARKER'
            $records.Count | Should -Be 0
        }

        It 'returns the raw response envelope' {
            $result = @(Get-PurviewRetentionRule -Raw)
            $result.Count | Should -Be 1
            $result[0].value.Count | Should -Be 3
        }

        It 'rejects raw with either filter before any request' {
            { Get-PurviewRetentionRule -Raw -Identity Pilot } | Should -Throw '*cannot be combined*'
            { Get-PurviewRetentionRule -Raw -Policy Example } | Should -Throw '*cannot be combined*'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
        }

        It 'redacts nested Admin API errors before emitting any records with Raw=<UseRaw>' -ForEach @(
            @{ UseRaw = $false }
            @{ UseRaw = $true }
        ) {
            Mock Invoke-WebRequest {
                @{
                    StatusCode = 200
                    Headers = @{ 'Content-Type' = 'text/plain' }
                    Content = '{"value":[{"Name":"Pilot"},{"ResultData":{"value":[{"ErrorData":{"ExceptionName":"sensitive-request-data"}}]}}]}'
                }
            } -ModuleName PurviewInternals
            $records = [System.Collections.Generic.List[object]]::new()
            $caught = try { Get-PurviewRetentionRule -Raw:$UseRaw | ForEach-Object { $records.Add($_) } } catch { $_ }
            $caught.Exception.Message | Should -BeExactly 'Purview reported that Get-RetentionComplianceRule failed.'
            $caught.ToString() | Should -Not -Match 'sensitive-request-data'
            $records.Count | Should -Be 0
        }
    }
}
