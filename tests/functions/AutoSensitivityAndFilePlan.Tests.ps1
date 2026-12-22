[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester consumes the discovery variables as test data.')]
param()

Describe 'Auto-sensitivity labeling and file plan properties' {
    BeforeDiscovery {
        $resources = @(
            @{
                Noun = 'AutoSensitivityLabelPolicy'; IdField = 'PolicyId'
                NewFields = @{
                    ApplySensitivityLabel = 'Pilot label'; Mode = 'TestWithoutNotifications'; Comment = ''
                    ExchangeLocation = @('All'); SharePointLocation = @('Pilot site'); OneDriveLocation = @('Pilot drive')
                }
                SetFields = @{
                    Mode = 'Disable'; Comment = ''; AddExchangeLocation = @('New mailbox')
                    RemoveExchangeLocation = @('Old mailbox'); AddSharePointLocation = @('New site')
                    RemoveSharePointLocation = @('Old site'); AddOneDriveLocation = @('New OneDrive')
                    RemoveOneDriveLocation = @('Old OneDrive')
                }
            }
            @{
                Noun = 'AutoSensitivityLabelRule'; IdField = 'RuleId'
                NewFields = @{
                    Policy = 'Pilot policy'; Comment = ''; Disabled = $false; Workload = 'Exchange'
                    ContentContainsSensitiveInformation = @{ Groups = @(@{ Name = 'Pilot group'; Count = 2 }) }
                }
                SetFields = @{
                    Comment = ''; Disabled = $false; ContentContainsSensitiveInformation = '{"Groups":[]}'
                }
            }
        )
        $operations = @(
            foreach ($resource in $resources) {
                foreach ($verb in 'New', 'Set', 'Remove') {
                    @{
                        Command = "$verb-Purview$($resource.Noun)"
                        Backend = "$verb-$($resource.Noun)"
                        Read = if ($verb -ne 'Remove') { "Get-$($resource.Noun)" }
                        Page = 'autosensitivitylabeling@mip'
                        Path = '/informationprotection/autosensitivitylabeling'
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
        $getters = @(
            @{
                Command = 'Get-PurviewAutoSensitivityLabelRule'; Backend = 'Get-AutoSensitivityLabelRule'
                Page = 'autosensitivitylabeling@mip'; Path = '/informationprotection/autosensitivitylabeling'
                IdentityFields = @('Identity', 'Name', 'DisplayName', 'RuleId', 'Guid', 'ImmutableId', 'ExchangeObjectId', 'Id')
            }
            foreach ($type in 'Citation', 'Department', 'Category', 'SubCategory', 'Authority', 'ReferenceId') {
                @{
                    Command = "Get-PurviewFilePlanProperty$type"; Backend = "Get-FilePlanProperty$type"
                    Page = 'datalifecyclemanagementlabels@mip'; Path = '/datalifecyclemanagement/microsoft365/labels'
                    IdentityFields = @('Name', 'DisplayName', 'UnrestrictedName', 'Identity', 'Guid', 'ImmutableId')
                }
            }
        )
        $getterShapes = foreach ($getter in $getters) {
            foreach ($shape in '[]', '[{"Name":"A"}]', '[{"Name":"A","value":42}]') {
                $getter + @{ JsonBody = $shape }
            }
        }
        $errorCases = @(
            $operations
            foreach ($getter in $getters) {
                $getter + @{ Raw = $false }
                $getter + @{ Raw = $true }
            }
        )
        $encodedErrorCases = foreach ($case in $errorCases) {
            foreach ($encoding in 'object array', 'string array') {
                $case + @{ Encoding = $encoding }
            }
        }
        $pipelineChanges = foreach ($operation in $inputCommands) {
            foreach ($change in 'revision', 'epoch', 'tenant') {
                $operation + @{ Change = $change }
            }
        }
    }

    BeforeEach {
        InModuleScope PurviewInternals {
            $script:autoSensitivityConnection = @{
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

        if ($Command -and $Command -notlike 'Get-*') {
            $identityParameter = if ($Command -like 'New-*') { 'Name' } else { 'Identity' }
            $arguments = $Fields.Clone()
            $arguments[$identityParameter] = 'Pilot'
        }
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:autoSensitivityConnection.Session
            $script:purviewPortalConnection = $script:autoSensitivityConnection.Connection
            $script:purviewPortalHeaders = $script:autoSensitivityConnection.Headers
            $script:purviewDisconnectEpoch = $script:autoSensitivityConnection.Epoch
            $script:purviewConnectionRevision = $script:autoSensitivityConnection.Revision
            Remove-Variable autoSensitivityConnection -Scope Script
        }
    }

    It '<Command> sends exactly the mapped parameters and Ucc headers' -ForEach $operations {
        $expected = $Fields.Clone()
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
            $sent.Parameters.psbase.Count | Should -Be $expected.psbase.Count
            foreach ($key in $expected.psbase.Keys) {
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
        & $Command -Identity Pilot -AdditionalParameters @{ Count = 0; Keys = 'service value' } -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
            $sent.CmdletName -eq $Backend -and $sent.Parameters.Contains('Count') -and $sent.Parameters['Count'] -eq 0 -and $sent.Parameters['Keys'] -eq 'service value'
        }
    }

    It '<Command> reserves Name regardless of casing' -ForEach $updates {
        foreach ($nameKey in 'Name', 'nAME') {
            { & $Command @arguments -AdditionalParameters @{ $nameKey = 'Another name' } -Confirm:$false } |
                Should -Throw '*duplicate or reserved*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'rejects a auto-sensitivity label rule with conflicting <OwnershipField> despite matching its rule GUID' -ForEach @(
        @{ OwnershipField = 'Policy'; OwnershipValue = 'Different' }
        @{ OwnershipField = 'PolicyName'; OwnershipValue = 'Different' }
        @{ OwnershipField = 'PolicyId'; OwnershipValue = '33333333-3333-3333-3333-333333333333' }
        @{ OwnershipField = 'PolicyGuid'; OwnershipValue = '33333333-3333-3333-3333-333333333333' }
    ) {
        Mock Invoke-WebRequest {
            $record = @{
                Name = 'Pilot'; RuleId = '11111111-1111-1111-1111-111111111111'
                Policy = 'Requested'; PolicyId = '22222222-2222-2222-2222-222222222222'
            }
            if ((ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'Get-AutoSensitivityLabelRule') {
                $record[$OwnershipField] = $OwnershipValue
            }
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @{ value = @($record) } -Depth 5
            }
        } -ModuleName PurviewInternals

        { New-PurviewAutoSensitivityLabelRule -Name Pilot -Policy Requested -PassThru -Confirm:$false } |
            Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
    }

    It 'corroborates write-side auto-sensitivity label policy ownership from <PolicyField>' -ForEach @(
        @{ PolicyField = 'PolicyId'; WrittenOwner = '22222222-2222-2222-2222-222222222222'; ReadOwner = '33333333-3333-3333-3333-333333333333' }
        @{ PolicyField = 'PolicyGuid'; WrittenOwner = '22222222-2222-2222-2222-222222222222'; ReadOwner = '33333333-3333-3333-3333-333333333333' }
        @{ PolicyField = 'Policy'; WrittenOwner = '22222222-2222-2222-2222-222222222222'; ReadOwner = '33333333-3333-3333-3333-333333333333' }
        @{ PolicyField = 'PolicyName'; WrittenOwner = 'Different'; ReadOwner = 'Requested' }
    ) {
        Mock Invoke-WebRequest {
            $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $record = @{ Name = 'Pilot'; RuleId = '11111111-1111-1111-1111-111111111111' }
            $record[$PolicyField] = if ($sent.CmdletName -eq 'New-AutoSensitivityLabelRule') { $WrittenOwner } else { $ReadOwner }
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @{ value = @($record) } -Depth 5
            }
        } -ModuleName PurviewInternals

        { New-PurviewAutoSensitivityLabelRule -Name Pilot -Policy Requested -PassThru -Confirm:$false } |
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
            $records = if ($sent.CmdletName -eq 'Get-AutoSensitivityLabelRule') {
                if ($sent.Contains('Parameters')) {
                    @{ Name = 'B'; $ParentField = '22222222-2222-2222-2222-222222222222'; RuleId = '33333333-3333-3333-3333-333333333333' }
                }
                else {
                    @{ Name = 'A'; $ParentField = '22222222-2222-2222-2222-222222222222' }
                }
            }
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @{ value = @($records) } -Depth 5
            }
        } -ModuleName PurviewInternals

        { Get-PurviewAutoSensitivityLabelRule -Identity A | Set-PurviewAutoSensitivityLabelRule -Comment test -PassThru -Confirm:$false } |
            Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 5
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $sent.CmdletName -eq 'Set-AutoSensitivityLabelRule' -and $sent.Parameters.Identity -ceq 'A'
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
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'Get-AutoSensitivityLabelRule'
        }
        {
            @{ Name = 'A'; RuleId = '11111111-1111-1111-1111-111111111111'; PolicyId = '22222222-2222-2222-2222-222222222222' } |
                Set-PurviewAutoSensitivityLabelRule -Comment test -PassThru -Confirm:$false
        } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
    }

    It '<Command> verifies its PassThru record with an identity-qualified Ucc readback' -ForEach $readbackCommands {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"value":[{"Name":"pIlOt","PolicyName":"Pilot policy"}],"ErrorData":{"Message":null}}'
            }
        } -ModuleName PurviewInternals -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Read
        }
        (& $Command @arguments -PassThru -Confirm:$false).Name | Should -BeExactly 'pIlOt'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
            $sent.CmdletName -ceq $Read -and $sent.Parameters.psbase.Count -eq 1 -and
                $sent.Parameters.Identity -ceq 'Pilot' -and $Headers['x-servicetype'] -ceq 'Ucc'
        }
    }

    It '<Command> requires canonical Name even with a matching assigned GUID' -ForEach $creates {
        Mock Invoke-WebRequest {
            $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $record = @{ $IdField = '11111111-1111-1111-1111-111111111111'; PolicyName = 'Pilot policy' }
            if ($sent.CmdletName -eq $Read) {
                $record.Name = 'Different'
                $record.DisplayName = 'Pilot'
            }
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @($record) -Compress
            }
        } -ModuleName PurviewInternals
        { & $Command @arguments -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
    }

    It 'rejects contradictory write ownership in <PolicyField> before readback' -ForEach @(
        @{ PolicyField = 'Policy'; Requested = 'Parent'; Written = 'Different' }
        @{ PolicyField = 'PolicyName'; Requested = 'Parent'; Written = 'Different' }
        @{ PolicyField = 'PolicyId'; Requested = '22222222-2222-2222-2222-222222222222'; Written = '33333333-3333-3333-3333-333333333333' }
        @{ PolicyField = 'PolicyGuid'; Requested = '22222222-2222-2222-2222-222222222222'; Written = '33333333-3333-3333-3333-333333333333' }
    ) {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @{ Name = 'Pilot'; $PolicyField = $Written }
            }
        } -ModuleName PurviewInternals
        { New-PurviewAutoSensitivityLabelRule -Name Pilot -Policy $Requested -PassThru -Confirm:$false } |
            Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'rejects an empty GUID policy before dispatch with or without PassThru' {
        foreach ($pass in $true, $false) {
            {
                New-PurviewAutoSensitivityLabelRule -Name Pilot -Policy ([guid]::Empty.ToString()) -PassThru:$pass -Confirm:$false
            } | Should -Throw '*valid parent policy*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'rejects a conflicting <Conflict> on rule readback' -ForEach @(
        @{
            Conflict = 'canonical name against display-name alias'
            InputRecord = @{ Name = 'A'; PolicyId = 'Parent' }
            WrittenRecord = @{}
            ReadRecord = @{ Name = 'B'; DisplayName = 'A'; PolicyId = 'Parent' }
        }
        @{
            Conflict = 'canonical name with matching identity'
            InputRecord = @{ Name = 'A'; Identity = 'A' }
            WrittenRecord = @{}
            ReadRecord = @{ Name = 'B'; Identity = 'A' }
        }
        @{
            Conflict = 'canonical name with matching RuleId'
            InputRecord = @{ Name = 'A'; RuleId = 'rule-a' }
            WrittenRecord = @{}
            ReadRecord = @{ Name = 'B'; RuleId = 'rule-a' }
        }
        @{
            Conflict = 'non-GUID piped RuleId'
            InputRecord = @{ Name = 'A'; Identity = 'A'; RuleId = 'rule-a' }
            WrittenRecord = @{}
            ReadRecord = @{ Name = 'A'; Identity = 'A'; RuleId = 'rule-b' }
        }
        @{
            Conflict = 'non-GUID write RuleId'
            InputRecord = @{ Name = 'A' }
            WrittenRecord = @{ RuleId = 'rule-a'; Guid = '11111111-1111-1111-1111-111111111111' }
            ReadRecord = @{ Name = 'A'; RuleId = 'rule-b'; Guid = '11111111-1111-1111-1111-111111111111' }
        }
        @{
            Conflict = 'primary Identity when a different field matches'
            InputRecord = @{ Identity = 'rule-a' }
            WrittenRecord = @{}
            ReadRecord = @{ DisplayName = 'rule-a'; Identity = 'rule-b' }
        }
    ) {
        Mock Invoke-WebRequest {
            $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $record = if ($sent.CmdletName -eq 'Set-AutoSensitivityLabelRule') { $WrittenRecord } else { $ReadRecord }
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject $record
            }
        } -ModuleName PurviewInternals
        { $InputRecord | Set-PurviewAutoSensitivityLabelRule -Comment test -PassThru -Confirm:$false } |
            Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
    }

    It 'pipes a rule with scalar value through <Command>' -ForEach @(
        @{ Command = 'Set-PurviewAutoSensitivityLabelRule'; Backend = 'Set-AutoSensitivityLabelRule'; Fields = @{ Comment = 'Changed' } }
        @{ Command = 'Remove-PurviewAutoSensitivityLabelRule'; Backend = 'Remove-AutoSensitivityLabelRule'; Fields = @{} }
    ) {
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '[{"Name":"A","value":42,"ResultData":null}]' }
        } -ModuleName PurviewInternals -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'Get-AutoSensitivityLabelRule'
        }
        Get-PurviewAutoSensitivityLabelRule | & $Command @Fields -Confirm:$false
        & $Command @Fields -InputObject @{ value = @(@{ Name = 'A'; value = 42 }) } -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $sent.CmdletName -ceq $Backend -and $sent.Parameters.Identity -ceq 'A'
        }
    }

    It 'requires comparable ownership on a created rule' {
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '[{"Name":"Pilot"}]' }
        } -ModuleName PurviewInternals
        { New-PurviewAutoSensitivityLabelRule -Name Pilot -Policy Requested -PassThru -Confirm:$false } |
            Should -Throw '*could not confirm a unique record*'
    }

    It 'does not use parent IDs as rule identities for removal' {
        $record = @{ PolicyId = '22222222-2222-2222-2222-222222222222'; PolicyGuid = '22222222-2222-2222-2222-222222222222' }
        { $record | Remove-PurviewAutoSensitivityLabelRule -Confirm:$false } | Should -Throw '*without an identity*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
        $record.RuleId = '11111111-1111-1111-1111-111111111111'
        $record | Remove-PurviewAutoSensitivityLabelRule -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.Parameters.Identity -ceq $record.RuleId
        }
    }

    It 'validates sensitive information JSON and structured depth before dispatch' {
        $object = @{}
        for ($level = 0; $level -lt 22; $level++) {
            $object = @{ Nested = $object }
        }
        foreach ($invalid in '{broken', ('[' * 22 + '0' + ']' * 22), $object) {
            {
                New-PurviewAutoSensitivityLabelRule -Name Pilot -Policy Parent -ContentContainsSensitiveInformation $invalid -Confirm:$false
            } | Should -Throw '*JSON*'
            {
                Set-PurviewAutoSensitivityLabelRule -Identity Pilot -ContentContainsSensitiveInformation $invalid -Confirm:$false
            } | Should -Throw '*JSON*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> maps to its Ucc route and filters each supported identity field locally' -ForEach $getters {
        foreach ($field in $IdentityFields) {
            Mock Invoke-WebRequest {
                @{
                    StatusCode = 200
                    Headers = @{ 'Content-Type' = 'application/json' }
                    Content = ConvertTo-Json -InputObject @(
                        @{ $field = 2; Marker = 'numeric' }
                        @{ $field = '02'; Marker = 'exact number' }
                        @{ $field = 'AbC'; Marker = 'exact name' }
                        @{ $field = 'AbC extra'; Marker = 'prefix' }
                    ) -Compress
                }
            } -ModuleName PurviewInternals
            (& $Command -Identity '02' -TenantId 'offline-override').Marker | Should -BeExactly 'exact number'
            (& $Command -Identity 'abc' -TenantId 'offline-override').Marker | Should -BeExactly 'exact name'
            @(& $Command -Identity 'AbC*' -TenantId 'offline-override').Count | Should -Be 0
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times (3 * $IdentityFields.Count) -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
            $sent.CmdletName -ceq $Backend -and -not $sent.Contains('Parameters') -and
                $Uri -eq 'https://purview.microsoft.com/apiproxy/admin/Beta/offline-override/InvokeCommand' -and
                $Headers['x-tid'] -ceq 'offline-override' -and $Headers['x-servicetype'] -ceq 'Ucc' -and
                $Headers['x-clientpage'] -ceq $Page -and $Headers['Referer'] -ceq "https://purview.microsoft.com$Path"
        }
    }

    It 'intersects rule and array-valued policy filters without coercion or wildcards' {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '[{"Name":"02","Policy":[2,"Other"]},{"Name":2,"Policy":["02"]},{"Name":"02","Policy":["Other","02"]},{"Name":"A","PolicyName":["OTHER","Parent"]},{"Name":"B","PolicyId":["Parent"]},{"Name":"C","PolicyGuid":["Parent"]}]'
            }
        } -ModuleName PurviewInternals
        @((Get-PurviewAutoSensitivityLabelRule -Identity '02' -Policy '02').Name) | Should -Be @('02')
        @((Get-PurviewAutoSensitivityLabelRule -Policy 'parent').Name) | Should -Be @('A', 'B', 'C')
        @(Get-PurviewAutoSensitivityLabelRule -Policy 'Par*').Count | Should -Be 0
    }

    It '<Command> preserves raw arrays and streams scalar value records from <JsonBody>' -ForEach $getterShapes {
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $JsonBody }
        } -ModuleName PurviewInternals
        $expected = ConvertFrom-Json -InputObject $JsonBody -NoEnumerate
        $rawResult = & $Command -Raw
        $rawResult.GetType().IsArray | Should -BeTrue
        $rawResult.Count | Should -Be $expected.Count
        $records = @(& $Command)
        $records.Count | Should -Be $expected.Count
        if ($expected.Count) {
            $rawResult[0].Name | Should -BeExactly 'A'
            $records[0].Name | Should -BeExactly 'A'
            $records[0].value | Should -Be $expected[0].value
        }
    }

    It '<Command> ignores null-valued ErrorData templates' -ForEach $getters {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"value":[{"Name":"A","value":42}],"ErrorData":{"Message":null,"ExceptionName":null}}'
            }
        } -ModuleName PurviewInternals
        (& $Command).value | Should -Be 42
        (& $Command -Raw).value[0].Name | Should -BeExactly 'A'
    }

    It '<Command> rejects Raw with filters before dispatch' -ForEach $getters {
        { & $Command -Raw -Identity Pilot } | Should -Throw '*cannot be combined*'
        if ($Command -eq 'Get-PurviewAutoSensitivityLabelRule') {
            { & $Command -Raw -Policy Pilot } | Should -Throw '*cannot be combined*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> redacts JSON errors in an encoded <Encoding> before emitting records' -ForEach $encodedErrorCases {
        $errorObject = @{ error = 'AUTOSENSITIVITY-RESPMARKER'; ResultStatus = 'Failed' }
        $element = if ($Encoding -eq 'string array') { ConvertTo-Json -InputObject $errorObject -Compress } else { $errorObject }
        $encodedArray = ConvertTo-Json -InputObject @($element) -Compress
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @{ value = @(@{ Name = 'A' }, @{ ResultData = $encodedArray }) } -Depth 5
            }
        } -ModuleName PurviewInternals
        $records = [System.Collections.Generic.List[object]]::new()
        $caught = try {
            & {
                if ($Command -like 'Get-*') {
                    & $Command -Raw:$Raw
                }
                else {
                    & $Command @arguments -Confirm:$false
                }
            } | ForEach-Object { $records.Add($_) }
        }
        catch { $_ }
        $caught.Exception.Message | Should -BeExactly "Purview reported that $Backend failed."
        ($global:Error | Out-String) | Should -Not -Match 'AUTOSENSITIVITY-RESPMARKER'
        $records.Count | Should -Be 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }
    It 'fails closed when JSON string nesting exceeds the decoder limit' {
        $encodedArray = '{"Name":"deep record"}'
        for ($depth = 0; $depth -lt 5; $depth++) {
            $encodedArray = ConvertTo-Json -InputObject @($encodedArray) -Compress
        }
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @{ ResultData = $encodedArray }
            }
        } -ModuleName PurviewInternals
        { Get-PurviewAutoSensitivityLabelRule -Raw } | Should -Throw '*Get-AutoSensitivityLabelRule failed*'
    }

}
