[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester resolves each test response body from the shared HTTP mock.')]
param()

Describe 'Get-PurviewClassificationType through the registered Proxy route' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:previousClassificationSession = $script:purviewPortalSession
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession.Cookies.SetCookies([uri]'https://purview.microsoft.com', 'XSRF-TOKEN=synthetic; Path=/')
        }
        Mock Test-PurviewConnectionRefreshRequired -ModuleName PurviewInternals { $false }
        Mock Update-PurviewConnectionSettings -ModuleName PurviewInternals { throw 'Unexpected connection refresh.' }
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            [pscustomobject]@{
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = $wireBody
            }
        }
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:previousClassificationSession
            Remove-Variable previousClassificationSession -Scope Script
        }
    }

    It 'defaults to the observed Home filter and returns an empty array' {
        $wireBody = '[]'
        $definitions = Get-PurviewClassificationType

        ($definitions -is [array]) | Should -BeTrue
        $definitions.Count | Should -Be 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Uri -ceq 'https://purview.microsoft.com/apiproxy/dgs/item/GetTypesV2?types=SensitiveInformationType,Sensitivity,Retention,TrainableClassifier' -and $Method -eq 'Get' -and $null -eq $Body
        }
    }

    It 'encodes the filter and preserves singleton definition and tag arrays and unknown fields' {
        $wireBody = '[{"DisplayName":"Example","Type":"Example & Test","TagRecords":[{"Name":"Synthetic","Details":{"DateText":"2026-01-01T00:00:00Z"}}],"Extension":true}]'
        $definitions = Get-PurviewClassificationType -Types 'Example & Test', 'Other/Type' -TenantId 'synthetic-tenant'

        ($definitions -is [array]) | Should -BeTrue
        $definitions.Count | Should -Be 1
        $definitions[0].DisplayName | Should -BeExactly 'Example'
        $definitions[0].Type | Should -BeExactly 'Example & Test'
        $definitions[0].Extension | Should -BeTrue
        ($definitions[0].TagRecords -is [array]) | Should -BeTrue
        $definitions[0].TagRecords.Count | Should -Be 1
        $definitions[0].TagRecords[0].Name | Should -BeExactly 'Synthetic'
        ($definitions[0].TagRecords[0].Details.DateText -is [string]) | Should -BeTrue
        $definitions[0].TagRecords[0].Details.DateText | Should -BeExactly '2026-01-01T00:00:00Z'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Uri -ceq 'https://purview.microsoft.com/apiproxy/dgs/item/GetTypesV2?types=Example%20%26%20Test,Other%2FType' -and
            $Method -eq 'Get' -and $null -eq $Body -and $Headers['x-tid'] -eq 'synthetic-tenant'
        }
    }

    It 'matches the native Home request with explicit types in order' {
        $wireBody = '[]'
        $null = Get-PurviewClassificationType -Types SensitiveInformationType,Sensitivity,Retention,TrainableClassifier
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Uri -ceq 'https://purview.microsoft.com/apiproxy/dgs/item/GetTypesV2?types=SensitiveInformationType,Sensitivity,Retention,TrainableClassifier' -and
            $Method -eq 'Get' -and $null -eq $Body
        }
    }

    It 'rejects <Scenario> without dispatch' -ForEach @(
        @{ Scenario = 'an empty list'; Names = @() }
        @{ Scenario = 'a null element'; Names = @('Sensitivity', $null) }
        @{ Scenario = 'an empty element'; Names = @('Sensitivity', '') }
        @{ Scenario = 'a blank element'; Names = @('Sensitivity', '  ') }
        @{ Scenario = 'surrounding whitespace'; Names = @(' Retention') }
        @{ Scenario = 'an embedded comma'; Names = @('Sensitivity,Retention') }
        @{ Scenario = 'a control character'; Names = @("Sensitive`nType") }
    ) {
        { Get-PurviewClassificationType -Types $Names } | Should -Throw
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'preserves empty TagRecords arrays' {
        $wireBody = '[{"DisplayName":"Example","Type":"Example","TagRecords":[]}]'
        $definitions = Get-PurviewClassificationType

        ($definitions[0].TagRecords -is [array]) | Should -BeTrue
        $definitions[0].TagRecords.Count | Should -Be 0
    }

    It 'rejects <Shape> instead of treating it as a definition' -ForEach @(
        @{ Shape = 'an unexpected object'; WireBody = '{}' }
        @{ Shape = 'an empty response'; WireBody = '' }
        @{ Shape = 'malformed JSON'; WireBody = '[{"Name":' }
    ) {
        { Get-PurviewClassificationType } | Should -Throw '*Expected an array of classification definitions*'
    }

    It 'reports a failed request once without returning the response body' {
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ StatusCode = 503; Content = 'private-fixture' }
        }
        $failure = { Get-PurviewClassificationType } | Should -Throw '*HTTP 503*' -PassThru
        $failure.ToString() | Should -Not -Match 'private-fixture'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'rejects <Shape> before emitting any definitions' -ForEach @(
        @{ Shape = 'a null entry'; WireBody = '[null]' }
        @{ Shape = 'a numeric entry'; WireBody = '[42]' }
        @{ Shape = 'a string entry'; WireBody = '["synthetic"]' }
        @{ Shape = 'a nested array entry'; WireBody = '[[]]' }
        @{ Shape = 'an object followed by null'; WireBody = '[{},null]' }
    ) {
        $emitted = [System.Collections.Generic.List[object]]::new()
        { Get-PurviewClassificationType | ForEach-Object { $emitted.Add($_) } } |
            Should -Throw '*Expected each classification definition to be an object*'
        $emitted.Count | Should -Be 0
    }

    It 'accepts definitions with optional fields absent and preserves case-distinct tag extension keys' {
        $wireBody = '[{},{"TagRecords":[{"Extension":{"X":1,"x":2}}]}]'
        $definitions = Get-PurviewClassificationType

        $definitions.Count | Should -Be 2
        ($definitions[0] -is [System.Management.Automation.OrderedHashtable]) | Should -BeTrue
        $definitions[0].Count | Should -Be 0
        $tags = $definitions[1]['TagRecords']
        ($tags -is [array]) | Should -BeTrue
        $tags.Count | Should -Be 1
        $extension = $tags[0]['Extension']
        $extension['X'] | Should -Be 1
        $extension['x'] | Should -Be 2
    }
}
