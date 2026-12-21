Describe 'Live-verified nodoc Purview getters' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:nodocPriorSession = $script:purviewPortalSession
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'fixture', '/', 'purview.microsoft.com'))
        }
        Mock Test-PurviewConnectionRefreshRequired { $false } -ModuleName PurviewInternals
        Mock Get-PurviewConnection { [pscustomobject]@{ TenantId = 'fixture-default' } } -ModuleName PurviewInternals
        Mock Invoke-WebRequest { throw 'Unexpected offline request.' } -ModuleName PurviewInternals
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:nodocPriorSession
            Remove-Variable nodocPriorSession -Scope Script
        }
    }

    It '<Command> sends GET for <Route> with the requested tenant' -ForEach @(
        @{ Command = 'Get-PurviewAiDefaultWorkspace'; Route = 'GetAiDefaultWorkspace'; Path = '/medeina/settings/datashare/defaultWorkspace' }
        @{ Command = 'Get-PurviewAiOversharingAssessment'; Route = 'GetAiOversharingAssessment'; Path = '/oversharing/api/v1/p4ai/assessment' }
        @{ Command = 'Get-PurviewInsiderRiskIndicatorProfile'; Route = 'GetInsiderRiskIndicatorProfiles'; Path = '/insiderrisk/insiderrisk/api/v1.0/{EncodedTenantId}/IptIndicatorProfilesWithCounts' }
        @{ Command = 'Get-PurviewInsiderRiskOnboardingChecklist'; Route = 'GetInsiderRiskOnboardingChecklist'; Path = '/insiderrisk/insiderrisk/api/v1.0/{EncodedTenantId}/OnboardingChecklist' }
        @{ Command = 'Get-PurviewComplianceManagerUserProfile'; Route = 'GetComplianceManagerUserProfile'; Path = '/cpm/v1.0/Users/Profile' }
        @{ Command = 'Get-PurviewComplianceManagerTenantFilter'; Route = 'GetComplianceManagerTenantFilters'; Path = '/cpm/v1.0/Tenant/Filters' }
        @{ Command = 'Get-PurviewComplianceManagerPremiumRegulationSummary'; Route = 'GetComplianceManagerPremiumRegulationSummary'; Path = '/cpm/v1.0/Regulations/PremiumRegulationSummary' }
        @{ Command = 'Get-PurviewComplianceManagerRegulationTemplate'; Route = 'GetComplianceManagerRegulationTemplates'; Path = '/cpm/v1.0/RegulationTemplates' }
        @{ Command = 'Get-PurviewEndpointDlpMachineCount'; Route = 'GetEndpointDlpMachineCount'; Path = '/edlp/dlpInternalApi/api/cloud/dlp/machines/count' }
        @{ Command = 'Get-PurviewEndpointDlpLogCollectionSetting'; Route = 'GetEndpointDlpLogCollectionSetting'; Path = '/edlp/dlpInternalApi/api/cloud/dlp/logCollectionsSetting' }
        @{ Command = 'Get-PurviewDispositionStatistic'; Route = 'GetDispositionStatistics'; Path = '/gws/DlmServices/api/v1.0/disposition/DispositionStatistics' }
        @{ Command = 'Get-PurviewInformationProtectionTenantInfo'; Route = 'GetInformationProtectionTenantInfo'; Path = '/aip/api/TenantInfo' }
        @{ Command = 'Get-PurviewSharePointAipSetting'; Route = 'GetSharePointAipIntegration'; Path = '/spo/admin/_api/SPO.Tenant/EnableAIPIntegration' }
        @{ Command = 'Get-PurviewSharePointAipSetting'; Route = 'GetSharePointSensitivityLabelForPdf'; Path = '/spo/admin/_api/SPO.Tenant/EnableSensitivityLabelForPDF' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Route = $Route; Path = $Path } {
            $entry = Get-PurviewRegisteredRoute -Name $Route
            $entry.path | Should -BeExactly $Path
            $entry.surface | Should -BeExactly 'Proxy'
            $entry.method | Should -BeExactly 'GET'
            $entry.stable | Should -BeTrue
        }

        $expectedUri = 'https://purview.microsoft.com/apiproxy' + $Path.Replace('{EncodedTenantId}', 'fixture-override')
        Mock Invoke-WebRequest {
            [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"Name":"fixture"}' }
        } -ModuleName PurviewInternals -ParameterFilter { $Uri -eq $expectedUri }
        if ($Command -eq 'Get-PurviewSharePointAipSetting') {
            Mock Invoke-WebRequest {
                [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":true}' }
            } -ModuleName PurviewInternals -ParameterFilter { $Uri -like '*/SPO.Tenant/Enable*' }
            $result = & $Command -TenantId 'fixture-override' -Raw
            $result.EnableAipIntegration.value | Should -BeTrue
            $result.EnableSensitivityLabelForPdf.value | Should -BeTrue
        }
        else {
            (& $Command -TenantId 'fixture-override').Name | Should -BeExactly 'fixture'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Method -eq 'Get' -and $Uri -ceq $expectedUri -and
            $Headers['tenantid'] -eq 'fixture-override' -and $Headers['x-tid'] -eq 'fixture-override'
        }
    }

    It 'substitutes the connected tenant in the Insider Risk path and headers' {
        Mock Invoke-WebRequest {
            [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"Completed":false}' }
        } -ModuleName PurviewInternals
        (Get-PurviewInsiderRiskOnboardingChecklist).Completed | Should -BeFalse
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Uri -ceq 'https://purview.microsoft.com/apiproxy/insiderrisk/insiderrisk/api/v1.0/fixture-default/OnboardingChecklist' -and
            $Headers['tenantid'] -eq 'fixture-default'
        }
    }

    It '<Getter> encodes the tenant path segment and preserves both tenant headers' -ForEach @(
        @{ Getter = 'Get-PurviewInsiderRiskIndicatorProfile'; Resource = 'IptIndicatorProfilesWithCounts' }
        @{ Getter = 'Get-PurviewInsiderRiskOnboardingChecklist'; Resource = 'OnboardingChecklist' }
    ) {
        Mock Invoke-WebRequest {
            [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{}' }
        } -ModuleName PurviewInternals
        $null = & $Getter -TenantId 'A/B #1'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Uri -ceq "https://purview.microsoft.com/apiproxy/insiderrisk/insiderrisk/api/v1.0/A%2FB%20%231/$Resource" -and
            $Headers['tenantid'] -ceq 'A/B #1' -and $Headers['x-tid'] -ceq 'A/B #1'
        }
    }

    Context 'Collection response shape' -ForEach @(
        @{ Getter = 'Get-PurviewAiOversharingAssessment' }
        @{ Getter = 'Get-PurviewInsiderRiskIndicatorProfile' }
        @{ Getter = 'Get-PurviewComplianceManagerRegulationTemplate' }
        @{ Getter = 'Get-PurviewDispositionStatistic' }
    ) {
        It '<Getter> streams the value envelope and preserves it in raw mode' {
            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    StatusCode = 200
                    Headers = @{ 'Content-Type' = 'application/json' }
                    Content = '{"value":[{"Name":"A"},{"Name":"B"}],"count":2}'
                }
            } -ModuleName PurviewInternals
            (& $Getter | ForEach-Object { $_.Name }) -join ',' | Should -BeExactly 'A,B'
            $raw = & $Getter -Raw
            $raw.count | Should -Be 2
            $raw.value.Name -join ',' | Should -BeExactly 'A,B'
        }

        It '<Getter> preserves the <Shape> JSON array through the transport' -ForEach @(
            @{ Shape = 'empty'; Payload = '[]'; Count = 0 }
            @{ Shape = 'singleton'; Payload = '[{"Name":"A","value":42}]'; Count = 1 }
        ) {
            Mock Invoke-WebRequest {
                [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $Payload }
            } -ModuleName PurviewInternals
            $raw = & $Getter -Raw
            ($raw -is [array]) | Should -BeTrue
            $raw.Count | Should -Be $Count

            $records = @(& $Getter | ForEach-Object { $_ })
            $records.Count | Should -Be $Count
            if ($Count -eq 1) {
                $raw[0].Name | Should -BeExactly 'A'
                $records[0].Name | Should -BeExactly 'A'
                $records[0].value | Should -Be 42
            }
        }

        It '<Getter> reports an HTTP failure' {
            Mock Invoke-WebRequest { [pscustomobject]@{ StatusCode = 403; Content = 'private-response' } } -ModuleName PurviewInternals
            { & $Getter } | Should -Throw -ExpectedMessage 'Purview apiproxy request failed for GET. HTTP 403.'
        }
    }

    It 'filters regulation templates by name or title using a case-insensitive wildcard' {
        Mock Invoke-WebRequest {
            [pscustomobject]@{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '[{"Name":"Privacy A","Id":1},{"name":"Regional Privacy","Id":2},{"Title":"Privacy B","Id":3},{"title":"Global Privacy","Id":4},{"Name":"Audit","Id":5},{"Id":6}]'
            }
        } -ModuleName PurviewInternals
        (Get-PurviewComplianceManagerRegulationTemplate -Name '*privacy*' | ForEach-Object { $_.Id }) -join ',' |
            Should -BeExactly '1,2,3,4'
        (Get-PurviewComplianceManagerRegulationTemplate -Name '*' | ForEach-Object { $_.Id }) -join ',' |
            Should -BeExactly '1,2,3,4,5'
    }

    It 'rejects raw mode and a name filter before dispatch' {
        { Get-PurviewComplianceManagerRegulationTemplate -Raw -Name '*' } | Should -Throw '-Raw cannot be combined with -Name.'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'combines Boolean SharePoint properties for the connected tenant and preserves both raw envelopes' {
        Mock Invoke-WebRequest {
            $json = if ($Uri -clike '*/EnableAIPIntegration') { '{"value":true,"extra":"fixture"}' } else { '{"value":false}' }
            [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $json }
        } -ModuleName PurviewInternals -ParameterFilter { $Uri -like '*/SPO.Tenant/Enable*' }
        $result = Get-PurviewSharePointAipSetting
        $result.PSObject.Properties.Name -join ',' | Should -BeExactly 'TenantId,EnableAipIntegration,EnableSensitivityLabelForPdf'
        $result.TenantId | Should -BeExactly 'fixture-default'
        $result.EnableAipIntegration | Should -BeTrue
        $result.EnableSensitivityLabelForPdf | Should -BeFalse
        $raw = Get-PurviewSharePointAipSetting -Raw
        $raw.PSObject.Properties.Name -join ',' | Should -BeExactly 'EnableAipIntegration,EnableSensitivityLabelForPdf'
        $raw.EnableAipIntegration.extra | Should -BeExactly 'fixture'
        $raw.EnableSensitivityLabelForPdf.value | Should -BeFalse
    }

    It 'accepts a scalar Boolean and handles a null SharePoint payload' {
        Mock Invoke-WebRequest {
            $json = if ($Uri -clike '*/EnableAIPIntegration') { 'true' } else { 'null' }
            [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $json }
        } -ModuleName PurviewInternals
        $result = Get-PurviewSharePointAipSetting
        $result.EnableAipIntegration | Should -BeTrue
        $result.EnableSensitivityLabelForPdf | Should -BeFalse
        $raw = Get-PurviewSharePointAipSetting -Raw
        $raw.EnableAipIntegration | Should -BeTrue
        $raw.EnableSensitivityLabelForPdf | Should -BeNullOrEmpty
    }

    It 'rejects malformed SharePoint setting <Payload> in default mode' -ForEach @(
        @{ Payload = '{"value":"false"}' }
        @{ Payload = '{"value":null}' }
        @{ Payload = '{"other":true}' }
        @{ Payload = '[{"value":true}]' }
    ) {
        Mock Invoke-WebRequest {
            [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $Payload }
        } -ModuleName PurviewInternals
        { Get-PurviewSharePointAipSetting } | Should -Throw "Purview SharePoint setting 'EnableAipIntegration' did not return a Boolean value."
    }

    It 'rejects an array containing <Boolean> in the <Setting> value' -ForEach @(
        @{ Setting = 'EnableAipIntegration'; Route = 'EnableAIPIntegration'; Boolean = 'true' }
        @{ Setting = 'EnableAipIntegration'; Route = 'EnableAIPIntegration'; Boolean = 'false' }
        @{ Setting = 'EnableSensitivityLabelForPdf'; Route = 'EnableSensitivityLabelForPDF'; Boolean = 'true' }
        @{ Setting = 'EnableSensitivityLabelForPdf'; Route = 'EnableSensitivityLabelForPDF'; Boolean = 'false' }
    ) {
        Mock Invoke-WebRequest {
            $json = if ($Uri -clike "*/$Route") { '{"value":[' + $Boolean + ']}' } else { '{"value":false}' }
            [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $json }
        } -ModuleName PurviewInternals
        { Get-PurviewSharePointAipSetting } | Should -Throw "Purview SharePoint setting '$Setting' did not return a Boolean value."
        $raw = Get-PurviewSharePointAipSetting -Raw
        ($raw.$Setting.value -is [array]) | Should -BeTrue
        $raw.$Setting.value.Count | Should -Be 1
    }
}

Describe 'CachedRoles validation retries' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:nodocPriorState = @{}
            foreach ($name in 'purviewPortalSession', 'purviewPortalConnection', 'purviewPortalHeaders', 'purviewDisconnectEpoch',
                'purviewConnectionRevision', 'purviewConnectionIdentity', 'purviewAccessTokenCache',
                'purviewAccessTokenCacheFingerprint', 'purviewRetainedBrowserProfile') {
                $script:nodocPriorState[$name] = Get-Variable -Name $name -Scope Script -ValueOnly -ErrorAction Ignore
            }
            $script:nodocDelays = [System.Collections.Generic.List[int]]::new()
            $script:nodocStatuses = [System.Collections.Generic.Queue[int]]::new()
            Mock Start-Sleep { $script:nodocDelays.Add($Seconds) }
            Mock Invoke-WebRequest {
                [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{}' }
            }
            Mock Invoke-WebRequest {
                $status = $script:nodocStatuses.Dequeue()
                if ($status -ne 200) {
                    $response = [Net.Http.HttpResponseMessage]::new([Net.HttpStatusCode]$status)
                    throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('Fixture HTTP failure', $response)
                }
                [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{}' }
            } -ParameterFilter { $Uri -like '*/GetCachedRoles?*' }
        }
    }

    AfterEach {
        InModuleScope PurviewInternals {
            if ($script:purviewPortalSession -and $script:purviewPortalSession -ne $script:nodocPriorState.purviewPortalSession) {
                $script:purviewPortalSession.Dispose()
            }
            foreach ($name in $script:nodocPriorState.Keys) {
                Set-Variable -Name $name -Scope Script -Value $script:nodocPriorState[$name]
            }
            Remove-Variable nodocPriorState, nodocDelays, nodocStatuses -Scope Script
        }
    }

    It 'recovers from <Statuses> and records only the successful validation' -ForEach @(
        @{ Statuses = @(502, 200); Delays = '1' }
        @{ Statuses = @(503, 504, 200); Delays = '1,2' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Statuses = $Statuses; Delays = $Delays } {
            foreach ($status in $Statuses) { $script:nodocStatuses.Enqueue($status) }
            $connection = Set-PurviewConnectionSettingsCore -SccAuth 'fixture-auth' -Xsrf 'fixture-xsrf'
            $connection.Validation | Where-Object Name -eq 'GetCachedRoles' | Select-Object -ExpandProperty StatusCode | Should -Be 200
            $script:nodocDelays -join ',' | Should -BeExactly $Delays
            Should -Invoke Invoke-WebRequest -Exactly -Times $Statuses.Count -ParameterFilter { $Uri -like '*/GetCachedRoles?*' }
            Should -Invoke Invoke-WebRequest -Exactly -Times 1 -ParameterFilter { $Uri -like '*/getSpaAuthCode' }
        }
    }

    It 'recovers from a returned HTTP 503 on a supplied web session' {
        InModuleScope PurviewInternals {
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $session.MaximumRetryCount = 4
            $session.Cookies.Add([Net.Cookie]::new('sccauth', 'fixture-auth', '/', 'purview.microsoft.com'))
            $session.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'fixture-xsrf', '/', 'purview.microsoft.com'))
            $script:nodocStatuses.Enqueue(503)
            $script:nodocStatuses.Enqueue(200)
            Mock Invoke-WebRequest {
                $WebSession.MaximumRetryCount = $MaximumRetryCount
                [pscustomobject]@{
                    StatusCode = $script:nodocStatuses.Dequeue()
                    Headers = @{ 'Content-Type' = 'application/json' }
                    Content = '{}'
                }
            } -ParameterFilter { $Uri -like '*/GetCachedRoles?*' }

            $connection = Set-PurviewConnectionSettingsCore -WebSession $session
            ($connection.Validation | Where-Object Name -eq 'GetCachedRoles').StatusCode | Should -Be 200
            $script:nodocDelays -join ',' | Should -BeExactly '1'
            $session.MaximumRetryCount | Should -Be 4
            Should -Invoke Invoke-WebRequest -Exactly -Times 2 -ParameterFilter {
                $Uri -like '*/GetCachedRoles?*' -and $MaximumRetryCount -eq 0
            }
        }
    }

    It 'stops at CachedRoles after <Statuses> and preserves the connection error contract' -ForEach @(
        @{ Statuses = @(502, 503, 504); Delays = '1,2' }
        @{ Statuses = @(400); Delays = '' }
        @{ Statuses = @(401); Delays = '' }
        @{ Statuses = @(403); Delays = '' }
        @{ Statuses = @(404); Delays = '' }
        @{ Statuses = @(502, 401); Delays = '1' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Statuses = $Statuses; Delays = $Delays } {
            foreach ($status in $Statuses) { $script:nodocStatuses.Enqueue($status) }
            { Set-PurviewConnectionSettingsCore -SccAuth 'fixture-auth' -Xsrf 'fixture-xsrf' } |
                Should -Throw -ExpectedMessage 'Purview connection validation failed at CachedRoles. Reconnect and try again.' -ErrorId 'PurviewConnectionValidationFailed*'
            $script:nodocDelays -join ',' | Should -BeExactly $Delays
            Should -Invoke Invoke-WebRequest -Exactly -Times $Statuses.Count
            [object]::ReferenceEquals($script:purviewPortalSession, $script:nodocPriorState.purviewPortalSession) | Should -BeTrue
        }
    }

    It 'stops before the next dispatch if <State> changes during the delay' -ForEach @(
        @{ State = 'purviewDisconnectEpoch'; ErrorId = 'PurviewPortalDisconnected' }
        @{ State = 'purviewConnectionRevision'; ErrorId = 'PurviewPortalConnectionChanged' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ State = $State; ErrorId = $ErrorId } {
            $script:nodocStatuses.Enqueue(502)
            Mock Start-Sleep {
                $script:nodocDelays.Add($Seconds)
                Set-Variable -Name $State -Scope Script -Value ([object]::new())
            }
            { Set-PurviewConnectionSettingsCore -SccAuth 'fixture-auth' -Xsrf 'fixture-xsrf' } |
                Should -Throw -ErrorId "$ErrorId*"
            $script:nodocDelays -join ',' | Should -BeExactly '1'
            Should -Invoke Invoke-WebRequest -Exactly -Times 1
        }
    }
}

Describe 'CachedRoles validation over loopback HTTP' {
    It 'sends exactly <Statuses> for <Scenario> and retains only safe error records' -ForEach @(
        @{ Scenario = 'recovery'; Statuses = @(503, 200); Success = $true; Delay = '1' }
        @{ Scenario = 'two retries'; Statuses = @(502, 503, 200); Success = $true; Delay = '1,2' }
        @{ Scenario = 'mixed gateway failures'; Statuses = @(502, 503, 504); Success = $false; Delay = '1,2' }
        @{ Scenario = 'persistent failure'; Statuses = @(503, 503, 503); Success = $false; Delay = '1,2' }
        @{ Scenario = 'HTML gateway page'; Statuses = @(503, 200); Html = $true; Success = $true; Delay = '1' }
        @{ Scenario = 'HTTP 200 HTML'; Statuses = @(200); Html = $true; Success = $false; Delay = '' }
        @{ Scenario = 'unauthorized'; Statuses = @(401); Success = $false; Delay = '' }
        @{ Scenario = 'forbidden'; Statuses = @(403); Success = $false; Delay = '' }
        @{ Scenario = 'canceled'; Statuses = @(200); Cancel = $true; Success = $false; Delay = '' }
    ) {
        $request = {
            param($Manifest, $Port, $Cancel)
            $ErrorActionPreference = 'Stop'
            $module = Import-Module $Manifest -PassThru
            & $module {
                param($Port, $Cancel)
                $script:nodocLoopbackPort = $Port
                $script:nodocCancel = $Cancel
                $script:nodocLoopbackDelays = [System.Collections.Generic.List[int]]::new()
                $PSDefaultParameterValues = @{ 'Invoke-WebRequest:MaximumRetryCount' = 1 }
                function script:Start-Sleep {
                    param($Seconds)
                    $script:nodocLoopbackDelays.Add($Seconds)
                }
                function script:Invoke-WebRequest {
                    [CmdletBinding()]
                    param($Uri, $Method, $WebSession, $Headers, $ConnectionTimeoutSeconds, $OperationTimeoutSeconds,
                        $MaximumRetryCount, [switch]$SkipHttpErrorCheck)

                    if ($Uri -notlike '*/GetCachedRoles?*') {
                        return [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{}' }
                    }
                    $PSBoundParameters.Uri = "http://127.0.0.1:$script:nodocLoopbackPort$(([uri]$Uri).PathAndQuery)"
                    $response = Microsoft.PowerShell.Utility\Invoke-WebRequest @PSBoundParameters -RetryIntervalSec 1
                    if ($script:nodocCancel) {
                        throw [OperationCanceledException]::new('HTTP 503 cancellation-body-marker')
                    }
                    return $response
                }

                try { throw 'pre-existing unrelated error' } catch { $previous = $global:Error[0] }
                $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                try {
                    $session.Proxy = [Net.WebProxy]::new()
                    $session.MaximumRetryCount = 4
                    $session.Cookies.Add([Net.Cookie]::new('sccauth', 'fixture-auth', '/', 'purview.microsoft.com'))
                    $session.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'synthetic-xsrf-marker', '/', 'purview.microsoft.com'))

                    $connection = $null
                    $failureId = $null
                    $failureMessage = $null
                    try { $connection = Set-PurviewConnectionSettingsCore -WebSession $session }
                    catch {
                        $failureId = $_.FullyQualifiedErrorId
                        $failureMessage = $_.Exception.Message
                    }

                    $records = $global:Error.ToArray()
                    $inspection = foreach ($record in $records) {
                        $record.Exception.ToString()
                        $record.ErrorDetails.Message
                        $record.TargetObject | Out-String
                        $record.TargetObject.Headers | Out-String
                        $record.Exception.Response.Headers | Out-String
                        $record.Exception.Response.RequestMessage.Headers | Out-String
                    }
                    [pscustomobject]@{
                        Connected = $null -ne $connection
                        FailureId = $failureId
                        FailureMessage = $failureMessage
                        Delays = $script:nodocLoopbackDelays -join ','
                        RetriesRestored = $session.MaximumRetryCount -eq 4
                        PreviousRetained = $global:Error.Contains($previous)
                        RawHttpErrors = @($records | Where-Object { $_.Exception -is [Microsoft.PowerShell.Commands.HttpResponseException] }).Count
                        Diagnostics = $inspection -join ' '
                    }
                }
                finally { $session.Dispose() }
            } $Port $Cancel
        }

        $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
        $runner = [powershell]::Create()
        try {
            $listener.Start()
            $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
            $null = $runner.AddScript($request.ToString()).AddArgument($manifest).AddArgument($listener.LocalEndpoint.Port).AddArgument([bool]$Cancel)
            $operation = $runner.BeginInvoke()
            $deadline = [Diagnostics.Stopwatch]::StartNew()
            $attempts = 0
            while (-not $operation.IsCompleted -and $deadline.Elapsed.TotalSeconds -lt 15) {
                if (-not $listener.Pending()) {
                    $null = $operation.AsyncWaitHandle.WaitOne(10)
                    continue
                }
                $client = $listener.AcceptTcpClient()
                try {
                    $stream = $client.GetStream()
                    $stream.ReadTimeout = 5000
                    $reader = [IO.StreamReader]::new($stream, [Text.Encoding]::ASCII)
                    $reader.ReadLine() | Should -BeExactly 'GET /api/v2/auth/GetCachedRoles?refreshCache=false HTTP/1.1'
                    $headers = while ($line = $reader.ReadLine()) { $line }
                    $headers | Should -Contain 'x-xsrf-token: synthetic-xsrf-marker'
                    $status = $Statuses[[Math]::Min($attempts, $Statuses.Count - 1)]
                    $attempts++
                    $contentType = 'application/json'
                    $body = '{"marker":"synthetic-body-marker"}'
                    if ($Html -and $attempts -eq 1) {
                        $contentType = 'text/html'
                        $body = '<html>synthetic-body-marker</html>'
                    }
                    $reply = "HTTP/1.1 $status Fixture`r`nContent-Type: $contentType`r`nContent-Length: $($body.Length)`r`nConnection: close`r`n`r`n$body"
                    $bytes = [Text.Encoding]::ASCII.GetBytes($reply)
                    $stream.Write($bytes, 0, $bytes.Length)
                }
                finally { $client.Dispose() }
            }
            $operation.IsCompleted | Should -BeTrue
            $result = $runner.EndInvoke($operation)
            $runner.Streams.Error | Should -HaveCount 0
            $attempts | Should -Be $Statuses.Count
            $result.Connected | Should -Be $Success
            if (-not $Success) {
                $result.FailureId | Should -BeLike 'PurviewConnectionValidationFailed*'
                $result.FailureMessage | Should -BeExactly 'Purview connection validation failed at CachedRoles. Reconnect and try again.'
            }
            $result.Delays | Should -BeExactly $Delay
            $result.RetriesRestored | Should -BeTrue
            $result.PreviousRetained | Should -BeTrue
            $result.RawHttpErrors | Should -Be 0
            $result.Diagnostics | Should -Not -Match '(synthetic-(xsrf|body)|cancellation-body)-marker'
        }
        finally {
            $listener.Stop()
            $runner.Dispose()
        }
    }
}
