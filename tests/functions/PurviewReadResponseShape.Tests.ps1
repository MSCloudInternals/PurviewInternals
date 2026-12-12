Describe 'Account and Catalog read response validation' {
    It 'handles textual feature booleans without treating false as enabled' {
        Mock Invoke-PurviewServiceRequest -ModuleName PurviewInternals {
            ConvertFrom-Json '{"features":{"one":"false","two":true}}'
        }

        $features = @(Get-PurviewAccountFeature -Name one, two, absent)
        $features.Enabled | Should -Be @($false, $true, $false)
    }

    It 'rejects a malformed or unsupported feature response <ResponseJson> without emitting records' -ForEach @(
        @{ ResponseJson = '{}' }
        @{ ResponseJson = '{"features":{"first":true,"second":"unknown"}}' }
    ) {
        Mock Invoke-PurviewServiceRequest -ModuleName PurviewInternals {
            ConvertFrom-Json -InputObject $ResponseJson -NoEnumerate
        }

        $records = [System.Collections.Generic.List[object]]::new()
        {
            Get-PurviewAccountFeature -Name first, second -ErrorAction SilentlyContinue |
                ForEach-Object { $records.Add($_) }
        } | Should -Throw '*feature response*'
        $records | Should -HaveCount 0
    }

    It 'preserves a denied permission for a missing action in an empty map' {
        Mock Invoke-PurviewServiceRequest -ModuleName PurviewInternals { ConvertFrom-Json '{}' }

        (Get-PurviewAccountPermission -Action absent).Allowed | Should -BeFalse
    }

    It 'rejects a permission error envelope without disclosing its content' {
        Mock Invoke-PurviewServiceRequest -ModuleName PurviewInternals {
            ConvertFrom-Json '{"ErrorData":{"ErrorMessage":"synthetic-private-message"}}'
        }

        $failure = { Get-PurviewAccountPermission -Action read } |
            Should -Throw '*permission response*' -PassThru
        $failure.Exception.Message | Should -Not -Match 'synthetic-private-message'
    }

    It 'rejects a malformed Catalog result from <Command>' -ForEach @(
        @{ Command = 'Search-PurviewCatalog'; Parameters = @{ Keyword = 'test' } }
        @{ Command = 'Get-PurviewCatalogOverview'; Parameters = @{} }
    ) {
        Mock Invoke-PurviewServiceRequest -ModuleName PurviewInternals { ConvertFrom-Json '{}' }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { ConvertFrom-Json '{}' }

        { & $Command @Parameters } | Should -Throw '*Catalog search response*'
    }

    It 'preserves a valid empty Catalog results array' {
        Mock Invoke-PurviewServiceRequest -ModuleName PurviewInternals {
            ConvertFrom-Json '{"@search.count":0,"value":[]}'
        }
        $result = Search-PurviewCatalog -Keyword 'test'
        $result.ReturnedCount | Should -Be 0
        $result.Results | Should -HaveCount 0
    }
}

Describe 'Account and Catalog JSON shape at the web boundary' {
    It 'rejects <Scenario> in <Command>' -ForEach @(
        @{ Command = 'Get-PurviewAccountFeature'; Arguments = @{ Name = 'one' }; Scenario = 'a singleton envelope array'; FixtureJson = '[{"features":{"one":true}}]'; ErrorPattern = '*feature response*' }
        @{ Command = 'Get-PurviewAccountPermission'; Arguments = @{ Action = 'read' }; Scenario = 'a singleton envelope array'; FixtureJson = '[{}]'; ErrorPattern = '*permission response*' }
        @{ Command = 'Search-PurviewCatalog'; Arguments = @{ Keyword = 'fixture' }; Scenario = 'a singleton envelope array'; FixtureJson = '[{"value":[]}]'; ErrorPattern = '*Catalog search response*' }
        @{ Command = 'Get-PurviewCatalogOverview'; Arguments = @{}; Scenario = 'a singleton envelope array'; FixtureJson = '[{"value":[]}]'; ErrorPattern = '*Catalog search response*' }
        @{ Command = 'Get-PurviewAccountFeature'; Arguments = @{ Name = 'one' }; Scenario = 'an explicit null value'; FixtureJson = '{"features":{"one":null}}'; ErrorPattern = '*feature response*' }
        @{ Command = 'Search-PurviewCatalog'; Arguments = @{ Keyword = 'fixture' }; Scenario = 'a null hit'; FixtureJson = '{"value":[null]}'; ErrorPattern = '*Catalog search response*' }
        @{ Command = 'Get-PurviewCatalogOverview'; Arguments = @{}; Scenario = 'a null hit'; FixtureJson = '{"value":[null]}'; ErrorPattern = '*Catalog search response*' }
    ) {
        Mock Get-PurviewAccessToken -ModuleName PurviewInternals { @{ AccessToken = 'synthetic' } }
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            [pscustomobject]@{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = $FixtureJson
            }
        }

        { & $Command @Arguments -ErrorAction SilentlyContinue } | Should -Throw $ErrorPattern
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }
}
