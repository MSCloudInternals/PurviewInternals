Describe 'Wave 8B nodoc Purview proxy getters' {
    Context '<Getter>' -ForEach @(
        @{ Getter = 'Get-PurviewRetentionEvent'; Path = '/di/find/RetentionEvent'; Envelope = 'ResultData' }
        @{ Getter = 'Get-PurviewCustomTag'; Path = '/di/find/CustomTag'; Envelope = 'ResultData' }
        @{ Getter = 'Get-PurviewInsiderRiskTag'; Path = '/di/Find/InsiderRiskTag'; Envelope = 'ResultData' }
        @{ Getter = 'Get-PurviewProtectionCompliancePolicy'; Path = '/di/find/ProtectionCompliancePolicy'; Envelope = 'ResultData' }
        @{ Getter = 'Get-PurviewBillingAccount'; Path = '/cbill/PurviewAccount' }
        @{ Getter = 'Get-PurviewBillingConfiguration'; Path = '/cbill/PurviewAccount/billing-config-details' }
        @{ Getter = 'Get-PurviewAIHubActionStatus'; Path = '/cpm/v1.0/Tenant/AIHubActionsStatus' }
        @{ Getter = 'Get-PurviewTenantContext'; Path = '/mtp/sccManagement/mgmt/TenantContext'; NoRaw = $true }
        @{ Getter = 'Get-PurviewRecommendedTask'; Path = '/purviewplatform/api/v1/insight/RecommendedTasks'; Envelope = 'value' }
        @{ Getter = 'Get-PurviewGetStartedTask'; Path = '/purviewplatform/api/v1/insight/GetStartedTasks'; Envelope = 'value' }
        @{
            Getter = 'Get-PurviewInsiderRiskPolicyMetric'
            Path = '/insiderrisk/insiderrisk/api/v1.0/{tenant}/PolicyMetrics'
            Envelope = 'value'
        }
        @{
            Getter = 'Get-PurviewInsiderRiskIndicatorProfileCount'
            Path = '/insiderrisk/insiderrisk/api/v1.0/{tenant}/IptIndicatorProfilesWithCounts'
            Envelope = 'value'
        }
    ) {
        BeforeEach {
            InModuleScope PurviewInternals {
                $script:wave8PreviousSession = $script:purviewPortalSession
                $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                $script:purviewPortalSession.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'fixture', '/', 'purview.microsoft.com'))
            }
            Mock Test-PurviewConnectionRefreshRequired { $false } -ModuleName PurviewInternals
            Mock Get-PurviewConnection { [pscustomobject]@{ TenantId = 'connected/A #1' } } -ModuleName PurviewInternals
            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    StatusCode = 200
                    Headers = @{ 'Content-Type' = 'application/json' }
                    Content = $payload
                }
            } -ModuleName PurviewInternals
        }

        AfterEach {
            InModuleScope PurviewInternals {
                $script:purviewPortalSession.Dispose()
                $script:purviewPortalSession = $script:wave8PreviousSession
                Remove-Variable wave8PreviousSession -Scope Script
            }
        }

        It 'sends one GET with the exact path and both raw tenant headers (<TenantMode>)' -ForEach @(
            @{ TenantMode = 'explicit'; Tenant = 'override/B +#2?%'; EncodedTenant = 'override%2FB%20%2B%232%3F%25' }
            @{ TenantMode = 'connected'; Tenant = 'connected/A #1'; EncodedTenant = 'connected%2FA%20%231' }
        ) {
            $payload = '{"name":"fixture"}'
            $expectedUri = 'https://purview.microsoft.com/apiproxy' + $Path.Replace('{tenant}', $EncodedTenant)
            if ($Envelope -eq 'ResultData') {
                $expectedUri += "?tenantid=$EncodedTenant"
            }
            $parameters = @{}
            if ($TenantMode -eq 'explicit') {
                $parameters.TenantId = $Tenant
            }

            ConvertTo-Json -InputObject (& $Getter @parameters) -Compress | Should -BeExactly $payload
            (Get-Command $Getter).Parameters.ContainsKey('Raw') | Should -Be (-not $NoRaw)
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $Method -eq 'GET' -and $Uri.OriginalString -ceq $expectedUri -and
                $Headers['tenantid'] -ceq $Tenant -and $Headers['x-tid'] -ceq $Tenant
            }
        }

        It 'redacts a failed HTTP response' {
            Mock Invoke-WebRequest {
                [pscustomobject]@{ StatusCode = 403; Content = 'private-response-body' }
            } -ModuleName PurviewInternals

            $failure = { & $Getter -TenantId 'private/tenant' } | Should -Throw -PassThru
            $failure.Exception.Message | Should -BeExactly 'Purview apiproxy request failed for GET. HTTP 403.'
        }

        It 'redacts a thrown transport error' {
            Mock Invoke-WebRequest { throw "private transport details for $Uri" } -ModuleName PurviewInternals

            $failure = { & $Getter -TenantId 'private/tenant' } | Should -Throw -PassThru
            $failure.Exception.Message | Should -BeExactly 'Purview apiproxy request failed for GET.'
        }

        It 'redacts the URI, tenant, and response body from HTML errors' {
            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    StatusCode = 200
                    Headers = @{ 'Content-Type' = 'text/html' }
                    Content = '<html><body>private-html-body</body></html>'
                }
            } -ModuleName PurviewInternals

            $tenant = 'a/b?c=1#d'
            $sensitiveData = 'purview\.microsoft\.com|a/b\?c=1#d|a%2Fb%3Fc%3D1%23d|private-html-body'
            $previousErrors = @($global:Error)
            $failure = { & $Getter -TenantId $tenant } | Should -Throw -PassThru
            $recordedErrors = @($global:Error | Where-Object { $_ -notin $previousErrors })

            $failure.Exception.Message | Should -BeExactly 'Purview apiproxy request returned HTML instead of the expected payload for GET.'
            ($failure | Out-String) | Should -Not -Match $sensitiveData
            $recordedErrors | Should -Not -BeNullOrEmpty
            ($recordedErrors | Out-String) | Should -Not -Match $sensitiveData
        }

        if (-not $NoRaw) {
            It 'streams the top-level <Shape> and preserves the raw payload' -ForEach @(
                @{ Shape = 'empty array'; Json = '[]'; Names = @() }
                @{ Shape = 'singleton array with a value property'; Json = '[{"name":"A","value":42}]'; Names = @('A') }
                @{ Shape = 'array with nulls'; Json = '[null,{"name":"A"},null,{"name":"B"}]'; Names = @('A', 'B') }
                @{ Shape = 'null'; Json = 'null'; Names = @() }
                @{ Shape = 'single null array'; Json = '[null]'; Names = @() }
            ) {
                $payload = $Json
                $records = @(& $Getter)
                $records | Should -HaveCount $Names.Count
                ($records.name -join ',') | Should -BeExactly ($Names -join ',')

                $rawOutput = @(& $Getter -Raw)
                $rawOutput | Should -HaveCount 1
                ConvertTo-Json -InputObject $rawOutput[0] -Depth 10 -Compress | Should -BeExactly $payload
            }
        }

        if ($Envelope) {
            It 'keeps the whole direct record when value is <Kind>' -ForEach @(
                @{ Kind = 'a string'; ValueJson = '"scalar"' }
                @{ Kind = 'a Boolean'; ValueJson = 'false' }
                @{ Kind = 'a number'; ValueJson = '42' }
                @{ Kind = 'null'; ValueJson = 'null' }
            ) {
                $payload = '{{"Name":"item","value":{0}}}' -f $ValueJson
                $records = @(& $Getter)
                $records | Should -HaveCount 1
                ConvertTo-Json -InputObject $records[0] -Depth 10 -Compress | Should -BeExactly $payload
                ConvertTo-Json -InputObject (& $Getter -Raw) -Depth 10 -Compress | Should -BeExactly $payload
            }

            It 'streams <Shape> from its envelope and preserves the raw envelope' -ForEach @(
                @{ Shape = 'a record array'; Items = '[{"name":"A"},null,{"name":"B"}]'; Names = @('A', 'B') }
                @{ Shape = 'a singleton record'; Items = '{"name":"A","value":42}'; Names = @('A') }
                @{ Shape = 'an empty array'; Items = '[]'; Names = @() }
                @{ Shape = 'null'; Items = 'null'; Names = @() }
                @{ Shape = 'a single null array'; Items = '[null]'; Names = @() }
            ) {
                $payload = '{{"{0}":{1},"metadata":"fixture"}}' -f $Envelope, $Items
                $records = @(& $Getter)
                $records | Should -HaveCount $Names.Count
                ($records.name -join ',') | Should -BeExactly ($Names -join ',')

                $rawOutput = @(& $Getter -Raw)
                $rawOutput | Should -HaveCount 1
                ConvertTo-Json -InputObject $rawOutput[0] -Depth 10 -Compress | Should -BeExactly $payload
            }
        }

        if (-not $NoRaw -and -not $Envelope) {
            It 'preserves the value property of a direct object response' {
                $payload = '{"value":{"name":"A"},"metadata":"fixture"}'

                ConvertTo-Json -InputObject (& $Getter) -Depth 10 -Compress | Should -BeExactly $payload
                ConvertTo-Json -InputObject (& $Getter -Raw) -Depth 10 -Compress | Should -BeExactly $payload
            }
        }
    }
}
