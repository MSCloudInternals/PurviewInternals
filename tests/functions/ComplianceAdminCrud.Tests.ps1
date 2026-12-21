[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester consumes the discovery variables as test data.')]
param()

Describe 'Compliance Admin CRUD commands' {
    BeforeDiscovery {
        $operations = @(
            @{
                Command = 'Set-PurviewAdaptiveScope'; Backend = 'Set-AdaptiveScope'; Read = 'Get-AdaptiveScope'
                Page = 'adaptivescope@permission'; Path = '/settings/adaptivescope'; IdField = 'ScopeId'
                Fields = @{ RawQuery = "Department -eq 'Research'"; Description = '' }
                Mapped = @{ RawQuery = "Department -eq 'Research'"; Comment = '' }
            }
            @{
                Command = 'Set-PurviewInformationBarrierSegment'; Backend = 'Set-OrganizationSegment'; Read = 'Get-OrganizationSegment'
                Page = 'informationbarriersegmentspurview@mip'; Path = '/informationbarrier/segments'; IdField = 'SegmentId'
                Fields = @{ UserGroupFilter = "Department -eq 'Research'" }
                Mapped = @{ UserGroupFilter = "Department -eq 'Research'" }
            }
            @{
                Command = 'Set-PurviewInformationBarrierPolicy'; Backend = 'Set-InformationBarrierPolicy'; Read = 'Get-InformationBarrierPolicy'
                Page = 'informationbarrierpoliciespurview@mip'; Path = '/informationbarrier/policies'; IdField = 'PolicyId'
                Fields = @{ State = 'Inactive'; SegmentsAllowed = @('Research'); ModerationAllowed = $false; Force = $true }
                Mapped = @{ State = 'Inactive'; SegmentsAllowed = @('Research'); ModerationAllowed = $false; Force = 'true' }
            }
            @{
                Command = 'New-PurviewAlertPolicy'; Backend = 'New-ProtectionAlert'; Read = 'Get-ProtectionAlert'
                Page = 'alertpolicies@scc'; Path = '/alerts/policies'; IdField = 'PolicyId'
                Fields = @{
                    Operation = @('FileDeleted'); Severity = 'High'; NotifyUser = @('alerts@example.test')
                    NotificationEnabled = $false; ThreatType = 'Activity'; AggregationType = 'SimpleAggregation'
                    Threshold = 0; TimeWindow = 5; Filter = "Operation -eq 'FileDeleted'"; Comment = ''; Disabled = $false
                }
                Mapped = @{
                    Category = 'Others'; Operation = @('FileDeleted'); Severity = 'High'; NotifyUser = @('alerts@example.test')
                    NotificationEnabled = $false; ThreatType = 'Activity'; AggregationType = 'SimpleAggregation'
                    Threshold = 0; TimeWindow = 5; Filter = "Operation -eq 'FileDeleted'"; Comment = ''; Disabled = $false
                }
            }
            @{
                Command = 'Set-PurviewAlertPolicy'; Backend = 'Set-ProtectionAlert'; Read = 'Get-ProtectionAlert'
                Page = 'alertpolicies@scc'; Path = '/alerts/policies'; IdField = 'PolicyId'
                Fields = @{
                    Severity = 'Informational'; NotifyUser = @(); NotificationEnabled = $false
                    Threshold = 0; TimeWindow = 5; Filter = ''; Comment = ''; Disabled = $true
                }
                Mapped = @{
                    Severity = 'Informational'; NotifyUser = @(); NotificationEnabled = $false
                    Threshold = 0; TimeWindow = 5; Filter = ''; Comment = ''; Disabled = $true
                }
            }
            @{
                Command = 'Remove-PurviewAlertPolicy'; Backend = 'Remove-ProtectionAlert'
                Page = 'alertpolicies@scc'; Path = '/alerts/policies'; IdField = 'PolicyId'
                Fields = @{}; Mapped = @{}
            }
        )
        $updates = $operations.Where({ $_.Command -like 'Set-*' })
        $inputCommands = $operations.Where({ $_.Command -notlike 'New-*' })
        $readbackCommands = $operations.Where({ $_.Read })
        $pipelineChanges = foreach ($operation in $inputCommands) {
            foreach ($change in 'revision', 'epoch') {
                $operation + @{ Change = $change }
            }
        }
    }

    BeforeEach {
        InModuleScope PurviewInternals {
            $script:complianceCrudConnection = @{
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
            $script:purviewPortalSession = $script:complianceCrudConnection.Session
            $script:purviewPortalConnection = $script:complianceCrudConnection.Connection
            $script:purviewPortalHeaders = $script:complianceCrudConnection.Headers
            $script:purviewDisconnectEpoch = $script:complianceCrudConnection.Epoch
            $script:purviewConnectionRevision = $script:complianceCrudConnection.Revision
            Remove-Variable complianceCrudConnection -Scope Script
        }
    }

    It '<Command> sends exactly the mapped parameters and Ucc headers' -ForEach $operations {
        $expected = $Mapped.Clone()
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
            $sent.Parameters.Count | Should -Be $expected.Count
            foreach ($key in $expected.Keys) {
                $sent.Parameters.Contains($key) | Should -BeTrue
                $actualJson = ConvertTo-Json -InputObject $sent.Parameters[$key] -Compress -Depth 5
                $expectedJson = ConvertTo-Json -InputObject $expected[$key] -Compress -Depth 5
                $actualJson | Should -BeExactly $expectedJson
            }
            $Method -eq 'Post' -and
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
            @{ Identity = $null; Guid = 'second'; Name = 'unused' }
            [pscustomobject]@{ Identity = ' '; $IdField = 'third'; Name = 'unused' }
            [pscustomobject]@{ Identity = [guid]::Empty; Name = 'fourth' }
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
        $expectedError = if ($Change -eq 'epoch') { '*connection was disconnected*' } else { '*connection changed*' }
        {
            & {
                [pscustomobject]@{ Name = 'first' }
                & (Get-Module PurviewInternals) {
                    param($ConnectionChange)
                    if ($ConnectionChange -eq 'epoch') {
                        $script:purviewDisconnectEpoch = [object]::new()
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
            $sent.CmdletName -eq $Backend -and $sent.Parameters.Identity -eq 'first'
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

    It 'rejects incompatible IB segments and Force-only updates' {
        { Set-PurviewInformationBarrierPolicy -Identity Pilot -SegmentsAllowed A -SegmentsBlocked B -Confirm:$false } |
            Should -Throw '*either SegmentsAllowed or SegmentsBlocked*'
        { Set-PurviewInformationBarrierPolicy -Identity Pilot -Force -Confirm:$false } |
            Should -Throw '*at least one update parameter*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'supports additional-only updates and preserves blocked segments with Force false' {
        Set-PurviewAdaptiveScope -Identity Pilot -AdditionalParameters @{ ExtraOption = 0 } -Confirm:$false
        Set-PurviewInformationBarrierPolicy -Identity Pilot -SegmentsBlocked Research -Force:$false -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
            $sent.CmdletName -eq 'Set-AdaptiveScope' -and $sent.Parameters.ExtraOption -eq 0
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
            $sent.CmdletName -eq 'Set-InformationBarrierPolicy' -and $sent.Parameters.SegmentsBlocked[0] -eq 'Research' -and
                -not $sent.Parameters.Contains('Force')
        }
    }

    It '<Command> rejects reserved keys and unsafe additional parameters' -ForEach $readbackCommands {
        $typedKey = @($Fields.Keys)[0]
        { & $Command @arguments -AdditionalParameters @{ $typedKey.ToUpperInvariant() = 'secret' } -Confirm:$false } |
            Should -Throw '*duplicate or reserved*'
        { & $Command @arguments -AdditionalParameters @{ TenantId = 'secret' } -Confirm:$false } |
            Should -Throw '*duplicate or reserved*'
        { & $Command @arguments -AdditionalParameters @{ ' ' = 'secret' } -Confirm:$false } |
            Should -Throw '*nonblank parameter names*'
        $nested = @{ Value = 'secret' }
        foreach ($index in 1..22) { $nested = @{ Value = $nested } }
        { & $Command @arguments -AdditionalParameters @{ ExtraOption = $nested } -Confirm:$false } |
            Should -Throw '*JSON depth limit of 20*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'reserves Adaptive Scope Comment even when Description is unbound' {
        { Set-PurviewAdaptiveScope -Identity Pilot -AdditionalParameters @{ Comment = 'reserved' } -Confirm:$false } |
            Should -Throw '*duplicate or reserved*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'validates declared JSON parameters without leaking parser input' {
        InModuleScope PurviewInternals {
            $command = Get-Command Set-PurviewAlertPolicy
            $valid = '{"enabled":false}'
            $bound = @{ AdditionalParameters = @{ ServiceJson = $valid } }
            $parameters = Get-PurviewComplianceCommandParameter -Command $command -BoundParameters $bound -JsonParameter ServiceJson
            $parameters.ServiceJson | Should -BeExactly $valid

            $bound.AdditionalParameters.ServiceJson = '{"sensitive-invalid-input":'
            { Get-PurviewComplianceCommandParameter -Command $command -BoundParameters $bound -JsonParameter ServiceJson } |
                Should -Throw 'A compliance command parameter requires valid JSON with a maximum depth of 20.'
        }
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
                    3 { '{"ResultData":[{"Name":"Pilot","Guid":"11111111-1111-1111-1111-111111111111"}]}' }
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

    It '<Command> refuses an ambiguous readback immediately' -ForEach $readbackCommands {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"value":[{"Name":"Pilot","Guid":"11111111-1111-1111-1111-111111111111"},{"Name":"Pilot","Guid":"22222222-2222-2222-2222-222222222222"}]}'
            }
        } -ModuleName PurviewInternals -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -like 'Get-*'
        }
        { & $Command @arguments -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> stops if the connection revision changes during readback' -ForEach $readbackCommands {
        Mock Invoke-WebRequest {
            & (Get-Module PurviewInternals) { $script:purviewConnectionRevision = [object]::new() }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[{"Name":"Pilot"}]}' }
        } -ModuleName PurviewInternals -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -like 'Get-*'
        }
        { & $Command @arguments -PassThru -Confirm:$false } | Should -Throw '*connection changed during the operation*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> stops after a connection change during the write' -ForEach $operations {
        Mock Invoke-WebRequest {
            & (Get-Module PurviewInternals) { $script:purviewConnectionRevision = [object]::new() }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
        } -ModuleName PurviewInternals
        if ($Read) {
            $arguments.PassThru = $true
        }
        { & $Command @arguments -Confirm:$false } | Should -Throw '*connection changed during the operation*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It '<Command> stops before another read if the connection changes during the retry delay' -ForEach $readbackCommands {
        Mock Start-Sleep {
            & (Get-Module PurviewInternals) { $script:purviewConnectionRevision = [object]::new() }
        } -ModuleName PurviewInternals
        { & $Command @arguments -PassThru -Confirm:$false } | Should -Throw '*connection changed during the operation*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'requires a matching assigned ID when the write returns one' {
        Mock Invoke-WebRequest {
            $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $content = if ($sent.CmdletName -like 'New-*') {
                '{"value":[{"PolicyId":"11111111-1111-1111-1111-111111111111"}]}'
            }
            else {
                '{"value":[{"Name":"Pilot","PolicyId":"22222222-2222-2222-2222-222222222222"},{"Name":"Pilot","PolicyId":"00000000-0000-0000-0000-000000000000"},{"Name":"Pilot","PolicyId":"11111111-1111-1111-1111-111111111111"}]}'
            }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $content }
        } -ModuleName PurviewInternals
        $output = @(New-PurviewAlertPolicy -Name Pilot -PassThru -Confirm:$false)
        $output.Count | Should -Be 1
        $output[0].PolicyId | Should -Be '11111111-1111-1111-1111-111111111111'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
    }

    It 'redacts a combined-envelope <FailureField> failure in <Phase>' -ForEach @(
        @{ Phase = 'write'; FailureField = 'ResultStatus'; ErrorJson = '{"value":[{"ResultData":[{"ResultStatus":"Failed"}]}]}' }
        @{ Phase = 'write'; FailureField = 'ErrorMessage'; ErrorJson = '{"value":[{"ResultData":{"value":[{"ErrorMessage":"sensitive-request-data"}]}}]}' }
        @{ Phase = 'readback'; FailureField = 'ResultStatus'; ErrorJson = '{"value":[{"ResultData":[{"ResultStatus":"Failed"}]}]}' }
        @{ Phase = 'readback'; FailureField = 'ErrorData'; ErrorJson = '{"value":[{"ResultData":{"value":[{"ErrorData":{"ExceptionName":"sensitive-request-data"}}]}}]}' }
    ) {
        Mock Invoke-WebRequest {
            $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $content = if ($Phase -eq 'write' -or $sent.CmdletName -eq 'Get-ProtectionAlert') { $ErrorJson } else { '{"value":[]}' }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'text/plain' }; Content = $content }
        } -ModuleName PurviewInternals

        $caught = try { New-PurviewAlertPolicy -Name Pilot -PassThru -Confirm:$false } catch { $_ }
        $expectedMessage = if ($Phase -eq 'write') {
            'Purview reported that New-ProtectionAlert failed.'
        }
        else {
            'New-ProtectionAlert completed, but PassThru could not confirm a unique record.'
        }
        $caught.Exception.Message | Should -BeExactly $expectedMessage
        $caught.ToString() | Should -Not -Match 'sensitive-request-data'
        $requests = if ($Phase -eq 'write') { 1 } else { 2 }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times $requests
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'accepts empty ErrorData templates in write and readback responses' {
        Mock Invoke-WebRequest {
            $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $content = if ($sent.CmdletName -eq 'New-ProtectionAlert') {
                '{"ResultStatus":"Success","ErrorData":{"ErrorCode":"","ErrorType":"","ErrorMessage":""},"ResultData":[{"Name":"Pilot"}]}'
            }
            else {
                '{"value":[{"ErrorData":{"ErrorCode":"","ErrorType":"  ","ErrorMessage":"","ExceptionName":" "},"ResultData":{"Name":"Pilot"}}]}'
            }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $content }
        } -ModuleName PurviewInternals

        $result = @(New-PurviewAlertPolicy -Name Pilot -PassThru -Confirm:$false)
        $result.Count | Should -Be 1
        $result[0].Name | Should -BeExactly 'Pilot'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
    }

    It 'rejects a readback with a conflicting GUID even when its name equals the piped GUID' {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"value":[{"Name":"11111111-1111-1111-1111-111111111111","Guid":"22222222-2222-2222-2222-222222222222"}]}'
            }
        } -ModuleName PurviewInternals -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'Get-ProtectionAlert'
        }

        {
            [pscustomobject]@{ Guid = '11111111-1111-1111-1111-111111111111' } |
                Set-PurviewAlertPolicy -Severity High -PassThru -Confirm:$false
        } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $sent.CmdletName -eq 'Set-ProtectionAlert' -and $sent.Parameters.Identity -eq '11111111-1111-1111-1111-111111111111'
        }
    }

    It 'uses the top-level write GUID alongside an empty value collection to verify the readback' {
        Mock Invoke-WebRequest {
            $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $content = if ($sent.CmdletName -eq 'New-ProtectionAlert') {
                '{"Guid":"11111111-1111-1111-1111-111111111111","value":[]}'
            }
            else {
                '{"value":[{"Name":"Pilot","Guid":"22222222-2222-2222-2222-222222222222"},{"Name":"Pilot","Guid":"11111111-1111-1111-1111-111111111111"}]}'
            }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $content }
        } -ModuleName PurviewInternals

        $result = @(New-PurviewAlertPolicy -Name Pilot -PassThru -Confirm:$false)
        $result.Count | Should -Be 1
        $result[0].Guid | Should -BeExactly '11111111-1111-1111-1111-111111111111'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
    }

    It 'rejects a write GUID that conflicts with the source field of a piped identity' {
        Mock Invoke-WebRequest {
            # The write and any readback both identify the wrong resource.
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"value":[{"Guid":"22222222-2222-2222-2222-222222222222"}]}'
            }
        } -ModuleName PurviewInternals

        {
            [pscustomobject]@{ Guid = '11111111-1111-1111-1111-111111111111' } |
                Set-PurviewAlertPolicy -Severity High -PassThru -Confirm:$false
        } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'Get-ProtectionAlert'
        }
    }

    It 'accepts a matching <TargetMode> GUID and a distinct secondary readback ID' -ForEach @(
        @{ TargetMode = 'pipeline' }
        @{ TargetMode = 'direct' }
    ) {
        Mock Invoke-WebRequest {
            $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $content = if ($sent.CmdletName -eq 'Set-ProtectionAlert') {
                '{"value":[{"Guid":"11111111-1111-1111-1111-111111111111"}]}'
            }
            else {
                '{"value":[{"Guid":"11111111-1111-1111-1111-111111111111","ExchangeObjectId":"33333333-3333-3333-3333-333333333333"}]}'
            }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $content }
        } -ModuleName PurviewInternals

        $guid = '11111111-1111-1111-1111-111111111111'
        $result = @(
            if ($TargetMode -eq 'pipeline') {
                [pscustomobject]@{ Guid = $guid } | Set-PurviewAlertPolicy -Severity High -PassThru -Confirm:$false
            }
            else {
                Set-PurviewAlertPolicy -Identity $guid -Severity High -PassThru -Confirm:$false
            }
        )
        $result.Count | Should -Be 1
        $result[0].Guid | Should -BeExactly $guid
        $result[0].ExchangeObjectId | Should -BeExactly '33333333-3333-3333-3333-333333333333'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
    }

    It 'requires a direct GUID target to match independently of the write GUID' {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"value":[{"Guid":"22222222-2222-2222-2222-222222222222"}]}'
            }
        } -ModuleName PurviewInternals

        {
            Set-PurviewAlertPolicy -Identity '11111111-1111-1111-1111-111111111111' -Severity High -PassThru -Confirm:$false
        } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
    }
}
