[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester consumes the discovery variables as test data.')]
param()

Describe 'File plan property CRUD' {
    BeforeDiscovery {
        $operations = foreach ($type in 'Citation', 'Department', 'Category', 'SubCategory', 'Authority', 'ReferenceId') {
            $fields = @{ Comment = '' }
            if ($type -eq 'Citation') {
                $fields.CitationJurisdiction = 'US'
            }
            if ($type -eq 'SubCategory') {
                $fields.ParentCategory = 'Finance'
            }
            @{
                Command = "New-PurviewFilePlanProperty$type"
                Backend = "New-FilePlanProperty$type"
                Read = "Get-FilePlanProperty$type"
                Fields = $fields
            }
            @{
                Command = "Remove-PurviewFilePlanProperty$type"
                Backend = "Remove-FilePlanProperty$type"
                Fields = @{}
            }
        }
        $operations = foreach ($operation in $operations) {
            $operation + @{
                Page = 'datalifecyclemanagementlabels@mip'
                Path = '/datalifecyclemanagement/microsoft365/labels'
            }
        }
        $creates = $operations.Where({ $_.Read })
        $inputCommands = $operations.Where({ -not $_.Read })
        $pipelineChanges = foreach ($operation in $inputCommands) {
            foreach ($change in 'revision', 'epoch', 'tenant') {
                $operation + @{ Change = $change }
            }
        }
        $readbackFailures = foreach ($operation in $creates) {
            foreach ($scenario in @(
                @{ Shape = 'missing'; Content = '{"value":[]}'; Attempts = 3 }
                @{ Shape = 'duplicate'; Content = '{"value":[{"Name":"Pilot"},{"Name":"Pilot"}]}'; Attempts = 1 }
                @{ Shape = 'different assigned ID'; Content = '{"value":[{"Name":"Pilot","Guid":"22222222-2222-2222-2222-222222222222"}]}'; Attempts = 3 }
                @{ Shape = 'different canonical name'; Content = '{"value":[{"Name":"Other","DisplayName":"Pilot","Guid":"11111111-1111-1111-1111-111111111111"}]}'; Attempts = 3 }
            )) {
                $operation + $scenario
            }
        }
    }

    BeforeEach {
        InModuleScope PurviewInternals {
            $script:filePlanCrudConnection = @{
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
            $script:purviewPortalSession = $script:filePlanCrudConnection.Session
            $script:purviewPortalConnection = $script:filePlanCrudConnection.Connection
            $script:purviewPortalHeaders = $script:filePlanCrudConnection.Headers
            $script:purviewDisconnectEpoch = $script:filePlanCrudConnection.Epoch
            $script:purviewConnectionRevision = $script:filePlanCrudConnection.Revision
            Remove-Variable filePlanCrudConnection -Scope Script
        }
    }

    It '<Command> sends exactly the mapped parameters and Ucc headers' -ForEach $operations {
        $expected = $Fields.Clone()
        $expected[$identityParameter] = 'Pilot'
        if ($Read) {
            $arguments.AdditionalParameters = @{ ExtraOption = @{ Enabled = $false } }
            $expected.ExtraOption = @{ Enabled = $false }
        }
        else {
            $expected.Confirm = $false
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

    It '<Command> redacts JSON errors before emitting records' -ForEach $operations {
        $errorObject = @{ error = 'FILEPLAN-RESPMARKER'; ResultStatus = 'Failed' }
        $element = ConvertTo-Json -InputObject $errorObject -Compress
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
                & $Command @arguments -Confirm:$false
            } | ForEach-Object { $records.Add($_) }
        }
        catch { $_ }
        $caught.Exception.Message | Should -BeExactly "Purview reported that $Backend failed."
        ($global:Error | Out-String) | Should -Not -Match 'FILEPLAN-RESPMARKER'
        $records.Count | Should -Be 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It '<Command> rejects reserved and malformed additional parameter names before dispatch' -ForEach $creates {
        foreach ($key in 'nAmE', 'Comment', 'CitationJurisdiction', 'ParentCategory', 'Identity', 'InputObject', 'TenantId', 'Confirm', 'AdditionalHeaders') {
            { & $Command @arguments -AdditionalParameters @{ $key = 'private-value' } -Confirm:$false } |
                Should -Throw '*duplicate or reserved*'
        }
        { & $Command @arguments -AdditionalParameters @{ ' Extra' = 1 } -Confirm:$false } |
            Should -Throw '*without surrounding whitespace*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'requires a nonblank parent category when creating a subcategory' {
        (Get-Command New-PurviewFilePlanPropertySubCategory).Parameters['ParentCategory'].Attributes.Mandatory |
            Should -Contain $true
        { New-PurviewFilePlanPropertySubCategory -Name Pilot -ParentCategory ' ' -Confirm:$false } |
            Should -Throw '*nonblank parent file plan category*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> retries an empty readback and returns only the exact record' -ForEach $creates {
        $readState = @{ Attempts = 0 }
        Mock Invoke-WebRequest {
            $content = if ($readState.Attempts++ -eq 0) {
                '{"value":[]}'
            }
            else {
                '{"value":[{"Name":"Pilot Extra"},{"Name":"pIlOt"},{"Name":"Other","DisplayName":"Pilot"}]}'
            }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $content }
        } -ModuleName PurviewInternals -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Read
        }
        $record = @(& $Command @arguments -TenantId 'offline-override' -PassThru -Confirm:$false)
        $record.Count | Should -Be 1
        $record[0] | Should -BeOfType ([pscustomobject])
        $record[0].Name | Should -BeExactly 'pIlOt'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 3
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
            $sent.CmdletName -ceq $Read -and -not $sent.Contains('Parameters') -and
                $Headers['x-tid'] -ceq 'offline-override' -and $Headers['x-servicetype'] -ceq 'Ucc'
        }
    }

    It '<Command> rejects <Shape> readback after <Attempts> attempt(s)' -ForEach $readbackFailures {
        Mock Invoke-WebRequest {
            $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $reply = if ($sent.CmdletName -eq $Read) {
                $Content
            }
            elseif ($Shape -eq 'duplicate') {
                '{}'
            }
            else {
                '{"value":[{"Name":"Pilot","Guid":"11111111-1111-1111-1111-111111111111"}]}'
            }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $reply }
        } -ModuleName PurviewInternals

        { & $Command @arguments -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times ($Attempts + 1)
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Backend
        }
    }

    It '<Command> redacts nested readback failures and stops retrying' -ForEach $creates {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"value":[{"Name":"Pilot"},{"ResultData":"[{\"Error\":\"FILEPLAN-READMARKER\",\"ResultStatus\":\"Failed\"}]"}]}'
            }
        } -ModuleName PurviewInternals -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Read
        }
        { & $Command @arguments -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        ($global:Error | Out-String) | Should -Not -Match 'FILEPLAN-READMARKER'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
    }

    It '<Command> stops readback retries if the active tenant changes' -ForEach $creates {
        Mock Start-Sleep {
            & (Get-Module PurviewInternals) {
                $script:purviewPortalConnection.TenantId = 'changed-tenant'
            }
        } -ModuleName PurviewInternals
        { & $Command @arguments -TenantId 'offline-override' -PassThru -Confirm:$false } |
            Should -Throw '*connection changed*request was already attempted*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
    }

    It '<Command> resolves the supported identifier fields in pipeline records' -ForEach $inputCommands {
        foreach ($field in 'Identity', 'Name', 'Guid', 'ImmutableId', 'Id') {
            [pscustomobject]@{ $field = "property-$field" } | & $Command -Confirm:$false
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                (ConvertFrom-Json -InputObject $Body).CmdletInput.Parameters.Identity -ceq "property-$field"
            }
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 5
    }

    It '<Command> accepts piped whole records and envelopes' -ForEach $inputCommands {
        @(
            @{ Keys = 'shadow'; Identity = 'first'; Name = 'unused' }
            [pscustomobject]@{ Identity = ' '; DisplayName = 'second' }
            @{ ResultData = @(@{ Guid = 'third' }, @{ Name = 'fourth' }) }
        ) | & $Command -Confirm:$false
        foreach ($expectedIdentity in 'first', 'second', 'third', 'fourth') {
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                (ConvertFrom-Json -InputObject $Body).CmdletInput.Parameters.Identity -ceq $expectedIdentity
            }
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
    }

    It '<Command> rejects empty identities, bare collections, and ambiguous envelopes' -ForEach $inputCommands {
        $bare = @(@{ Name = 'first' }, @{ Name = 'second' })
        { ,$bare | & $Command -Confirm:$false } | Should -Throw '*single compliance record*'
        { & $Command -Identity ' ' -Confirm:$false } | Should -Throw '*name or an assigned identity*'
        { & $Command -Identity '' -Confirm:$false } | Should -Throw '*null or empty*'
        { & $Command -InputObject @{ Name = ' ' } -Confirm:$false } | Should -Throw '*without an identity*'
        { & $Command -InputObject @{ ResultData = $bare; value = @() } -Confirm:$false } | Should -Throw '*Ambiguous*'
        { & $Command -InputObject @{ Keys = 'shadow'; Name = 'Outer'; value = $bare } -Confirm:$false } | Should -Throw '*Ambiguous*'
        { [pscustomobject]@{ Name = 'Outer'; value = $bare } | & $Command -Confirm:$false } | Should -Throw '*Ambiguous*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> rejects native and encoded ambiguous envelopes before dispatch' -ForEach $inputCommands {
        $inner = @{ Name = 'Inner' }
        foreach ($field in 'ResultData', 'value') {
            foreach ($shape in @($inner, @($inner), '{"Name":"Inner"}', '[{"Name":"Inner"}]')) {
                { @{ Keys = 'shadow'; Name = 'Outer'; $field = $shape } | & $Command -Confirm:$false } |
                    Should -Throw '*Ambiguous compliance input*'
            }
        }
        $nested = @{ ResultData = @(@{ Name = 'Inner'; value = '[{"Name":"Nested"}]' }) }
        { $nested | & $Command -Confirm:$false } | Should -Throw '*without nested envelopes*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> accepts an encoded collection envelope and preserves bracketed scalar fields' -ForEach $inputCommands {
        @(
            @{ ResultData = '[{"Name":"Encoded","value":"[draft]"}]' }
            @{ Name = 'Scalar'; ResultData = '{draft}'; value = '[draft]' }
        ) | & $Command -Confirm:$false
        foreach ($expectedIdentity in 'Encoded', 'Scalar') {
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                (ConvertFrom-Json -InputObject $Body).CmdletInput.Parameters.Identity -ceq $expectedIdentity
            }
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
    }

    It '<Command> never dispatches from a getter response with an ambiguous record' -ForEach $inputCommands {
        $getter = $Command -replace '^Remove-', 'Get-'
        $readBackend = $Backend -replace '^Remove-', 'Get-'
        $inner = @{ Name = 'Inner'; Guid = '22222222-2222-2222-2222-222222222222' }
        $shapes = @(
            @{ Value = $inner }
            @{ Value = @($inner) }
            @{ Value = (ConvertTo-Json -InputObject $inner -Compress) }
            @{ Value = (ConvertTo-Json -InputObject @($inner) -Compress) }
        )
        foreach ($field in 'ResultData', 'value', 'resultData', 'Value') {
            foreach ($shape in $shapes) {
                $ambiguous = @{ Name = 'Outer'; Guid = '11111111-1111-1111-1111-111111111111'; $field = $shape.Value }
                $responseJson = ConvertTo-Json -InputObject @{ value = @(@{ Name = 'Earlier sibling' }, $ambiguous) } -Depth 7
                Mock Invoke-WebRequest {
                    @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $responseJson }
                } -ModuleName PurviewInternals -ParameterFilter {
                    (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $readBackend
                }
                { & $getter | & $Command -Confirm:$false } | Should -Throw '*Ambiguous compliance response*'
            }
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 16
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Backend
        }
    }

    It '<Command> refuses dual envelopes in getter responses before dispatch' -ForEach $inputCommands {
        $getter = $Command -replace '^Remove-', 'Get-'
        $readBackend = $Backend -replace '^Remove-', 'Get-'
        $first = @(@{ Name = 'First'; Guid = '11111111-1111-1111-1111-111111111111' })
        $second = @(@{ Name = 'Second'; Guid = '22222222-2222-2222-2222-222222222222' })
        $firstJson = ConvertTo-Json -InputObject $first -Compress
        $secondJson = ConvertTo-Json -InputObject $second -Compress
        foreach ($envelope in @(
            @{ value = $first; ResultData = $second }
            @{ Value = $firstJson; resultData = $secondJson }
            @{ Value = $first; resultData = $secondJson }
            @{ value = $firstJson; ResultData = $second }
        )) {
            $responseJson = ConvertTo-Json -InputObject $envelope -Depth 7
            Mock Invoke-WebRequest {
                @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $responseJson }
            } -ModuleName PurviewInternals -ParameterFilter {
                (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $readBackend
            }
            { & $getter | & $Command -Confirm:$false } | Should -Throw '*Multiple response envelopes*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Backend
        }
    }

    It '<Command> rejects a getter envelope paired with any supported identity property' -ForEach $inputCommands {
        $getter = $Command -replace '^Remove-', 'Get-'
        $readBackend = $Backend -replace '^Remove-', 'Get-'
        $identityFields = 'ExchangeObjectId', 'ImmutableId', 'ImmutableIdentity', 'Guid', 'Identity', 'Id', 'Name', 'DisplayName'
        foreach ($field in $identityFields) {
            $responseJson = ConvertTo-Json -Depth 7 -InputObject @{
                $field = '11111111-1111-1111-1111-111111111111'
                ResultData = '[{"Name":"Inner","Guid":"22222222-2222-2222-2222-222222222222"}]'
            }
            Mock Invoke-WebRequest {
                @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $responseJson }
            } -ModuleName PurviewInternals -ParameterFilter {
                (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $readBackend
            }
            { & $getter | & $Command -Confirm:$false } | Should -Throw '*Ambiguous compliance response*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times $identityFields.Count
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Backend
        }
    }

    It '<Command> consumes normalized envelopes with bracketed scalar record fields without parse errors' -ForEach $inputCommands {
        $getter = $Command -replace '^Remove-', 'Get-'
        $readBackend = $Backend -replace '^Remove-', 'Get-'
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"value":[{"ResultData":[{"Name":"Native","value":"[draft]"}]},{"resultData":"[{\"Name\":\"Encoded\",\"Value\":\"{draft}\"}]"}]}'
            }
        } -ModuleName PurviewInternals -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $readBackend
        }

        $previousError = $global:Error[0]
        & $getter | & $Command -Confirm:$false
        [object]::ReferenceEquals($previousError, $global:Error[0]) | Should -BeTrue
        foreach ($expectedIdentity in 'Native', 'Encoded') {
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
                $sent.CmdletName -eq $Backend -and $sent.Parameters.Identity -ceq $expectedIdentity
            }
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 3
    }

    It '<Command> removes getter records by their strongest available identifier' -ForEach $inputCommands {
        $getter = $Command -replace '^Remove-', 'Get-'
        $readBackend = $Backend -replace '^Remove-', 'Get-'
        Mock Invoke-WebRequest {
            $records = @(
                @{ Name = 'Shared'; Guid = '11111111-1111-1111-1111-111111111111' }
                @{ Name = 'Shared'; Identity = [guid]::Empty; Guid = '22222222-2222-2222-2222-222222222222' }
                @{ Name = 'Shared'; Identity = ' '; Guid = '33333333-3333-3333-3333-333333333333' }
                @{ Name = 'Shared'; Identity = $null; Guid = '44444444-4444-4444-4444-444444444444' }
                @{ Name = 'Shared'; Identity = 'Shared'; ImmutableId = '55555555-5555-5555-5555-555555555555' }
                @{ DisplayName = 'Display only'; value = '[draft]' }
                @{ Keys = 'shadow'; Name = 'Shared'; Guid = '66666666-6666-6666-6666-666666666666' }
            )
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @{ value = $records } -Depth 5
            }
        } -ModuleName PurviewInternals -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $readBackend
        }

        & $getter -Identity '11111111-1111-1111-1111-111111111111' | & $Command -Confirm:$false
        & $getter | & $Command -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $sent.CmdletName -ceq $Backend -and $sent.Parameters.Identity -ceq '11111111-1111-1111-1111-111111111111'
        }
        foreach ($expectedIdentity in '22222222-2222-2222-2222-222222222222', '33333333-3333-3333-3333-333333333333',
            '44444444-4444-4444-4444-444444444444', '55555555-5555-5555-5555-555555555555',
            '66666666-6666-6666-6666-666666666666', 'Display only') {
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
                $sent.CmdletName -ceq $Backend -and $sent.Parameters.Identity -ceq $expectedIdentity
            }
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 10
    }

    It '<Command> rejects a contradictory canonical write name before any readback' -ForEach $creates {
        foreach ($assignedGuid in $false, $true) {
            $writeRecord = @{ Name = 'Other' }
            $readRecords = @(@{ Name = 'Other' }, @{ Name = 'Pilot' })
            if ($assignedGuid) {
                $writeRecord.Guid = '11111111-1111-1111-1111-111111111111'
                $readRecords[1].Guid = $writeRecord.Guid
            }
            Mock Invoke-WebRequest {
                $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
                $records = if ($sent.CmdletName -eq $Read) { $readRecords } else { $writeRecord }
                @{
                    StatusCode = 200
                    Headers = @{ 'Content-Type' = 'application/json' }
                    Content = ConvertTo-Json -InputObject @{ value = @($records) } -Depth 5
                }
            } -ModuleName PurviewInternals
            { & $Command @arguments -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -ceq $Backend
        }
    }

    It 'rejects contradictory <ParentField> in the <Phase> with assigned GUID <AssignedGuid>' -ForEach @(
        foreach ($field in 'ParentCategory', 'Category', 'ParentName', 'ParentId') {
            foreach ($phase in 'write', 'readback') {
                foreach ($assigned in $false, $true) {
                    @{ ParentField = $field; Phase = $phase; AssignedGuid = $assigned }
                }
            }
        }
    ) {
        $expectedParent = if ($ParentField -eq 'ParentId') { 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa' } else { 'ParentA' }
        $otherParent = if ($ParentField -eq 'ParentId') { 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb' } else { 'ParentB' }

        Mock Invoke-WebRequest {
            $isRead = (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'Get-FilePlanPropertySubCategory'
            $record = @{ Name = 'Sub' }
            $record[$ParentField] = if ($isRead -eq ($Phase -eq 'readback')) { $otherParent } else { $expectedParent }
            if ($AssignedGuid) {
                $record.Guid = '11111111-1111-1111-1111-111111111111'
            }
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @{ value = @($record) } -Depth 5
            }
        } -ModuleName PurviewInternals

        { New-PurviewFilePlanPropertySubCategory -Name Sub -ParentCategory $expectedParent -PassThru -Confirm:$false } |
            Should -Throw '*could not confirm a unique record*'
        $expectedCalls = if ($Phase -eq 'write') { 1 } else { 4 }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times $expectedCalls
    }

    It 'selects the same-name subcategory under the requested parent' {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"value":[{"Name":"Sub","Category":"ParentB"},{"Name":"Sub","ParentName":"parenta","ParentId":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"}]}'
            }
        } -ModuleName PurviewInternals -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'Get-FilePlanPropertySubCategory'
        }
        $record = New-PurviewFilePlanPropertySubCategory -Name Sub -ParentCategory ParentA -PassThru -Confirm:$false
        $record.ParentName | Should -BeExactly 'parenta'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
    }

    It 'rejects a changed parent GUID even when the requested parent name still matches' {
        Mock Invoke-WebRequest {
            $isRead = (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'Get-FilePlanPropertySubCategory'
            $parentId = if ($isRead) { 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb' } else { 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa' }
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @{ value = @(@{ Name = 'Sub'; ParentName = 'ParentA'; ParentId = $parentId }) }
            }
        } -ModuleName PurviewInternals
        { New-PurviewFilePlanPropertySubCategory -Name Sub -ParentCategory ParentA -PassThru -Confirm:$false } |
            Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
    }

    It 'rejects <Shape> structured parent evidence in the <Phase>' -ForEach @(
        foreach ($phase in 'write', 'readback') {
            @{ Phase = $phase; Shape = 'contradictory name'; Evidence = @{ Name = 'Legal'; Guid = '11111111-1111-1111-1111-111111111111' } }
            @{ Phase = $phase; Shape = 'unsupported object'; Evidence = @{ Label = 'Finance' } }
            @{ Phase = $phase; Shape = 'unsupported scalar'; Evidence = $true }
            @{ Phase = $phase; Shape = 'malformed identifier'; Evidence = @{ Name = @{ Value = 'Finance' }; DisplayName = 'Finance' } }
            @{ Phase = $phase; Shape = 'conflicting aliases'; Evidence = @{ Name = 'Finance'; DisplayName = 'Legal' } }
        }
    ) {
        Mock Invoke-WebRequest {
            $isRead = (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'Get-FilePlanPropertySubCategory'
            $parent = if ($isRead -eq ($Phase -eq 'readback')) { $Evidence } else { @{ Name = 'Finance' } }
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @{ value = @(@{ Name = 'Pilot'; ParentCategory = $parent; ParentName = 'Finance' }) } -Depth 7
            }
        } -ModuleName PurviewInternals

        { New-PurviewFilePlanPropertySubCategory -Name Pilot -ParentCategory Finance -PassThru -Confirm:$false } |
            Should -Throw '*could not confirm a unique record*'
        $expectedCalls = if ($Phase -eq 'write') { 1 } else { 4 }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times $expectedCalls
    }

    It 'accepts matching structured <Member> parent identifiers in both write and readback' -ForEach @(
        foreach ($member in 'Name', 'DisplayName', 'Identity', 'Id', 'Guid', 'ImmutableId') {
            @{ Member = $member; ExpectedParent = if ($member -in 'Name', 'DisplayName') { 'Finance' } else { '11111111-1111-1111-1111-111111111111' } }
        }
    ) {
        Mock Invoke-WebRequest {
            $isRead = (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'Get-FilePlanPropertySubCategory'
            $parent = @{ $Member = $ExpectedParent }
            if ($Member -eq 'Name') {
                $parent.Guid = '11111111-1111-1111-1111-111111111111'
            }
            $field = if ($isRead) { 'Category' } else { 'ParentCategory' }
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @{ value = @(@{ Name = 'Pilot'; $field = $parent }) } -Depth 7
            }
        } -ModuleName PurviewInternals

        $record = New-PurviewFilePlanPropertySubCategory -Name Pilot -ParentCategory $ExpectedParent -PassThru -Confirm:$false
        $record.Category.$Member | Should -BeExactly $ExpectedParent
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
    }
}
