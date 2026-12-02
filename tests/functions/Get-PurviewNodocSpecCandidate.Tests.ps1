Describe 'Get-PurviewNodocSpecCandidate' {
    It 'normalizes candidate routes from YAML inventory files' {
        $results = Get-PurviewNodocSpecCandidate -SpecPath (Join-Path $PSScriptRoot '..\assets\sample-spec.yml')

        $results | Should -HaveCount 2
        ($results | Where-Object Path -eq '/api/Auth/getToken').OperationId | Should -Be 'PurviewPortal.Auth.GetToken'
        ($results | Where-Object Path -eq '/api/Auth/getToken').Confidence | Should -Be 'high'
        ($results | Where-Object Path -eq '/di/find/DlpCompliancePolicy').Surface | Should -Be 'Proxy'
    }

    It 'preserves the export schemas and provenance for a route present in both inventories' {
        Mock Test-Path -ModuleName PurviewInternals {
            Microsoft.PowerShell.Management\Test-Path -LiteralPath $LiteralPath -PathType ($PathType ?? 'Any')
        }
        Mock Test-Path -ModuleName PurviewInternals { $false } -ParameterFilter {
            $LiteralPath -in @(
                'C:\GitHub\nodoc\specifications\nodoc-purview\specification'
                'C:\GitHub\nodoc\specifications\nodoc-purview-portal\specification'
            )
        }

        $spec = Get-Item -LiteralPath (Join-Path $PSScriptRoot '../assets/sample-spec.yml')
        $yaml = @(Get-PurviewNodocSpecCandidate -SpecPath $spec.FullName -Surface Portal)
        $packaged = @(Get-PurviewNodocSpecCandidate -Surface Portal | Where-Object Path -CEQ '/api/Auth/getToken')

        $yaml | Should -HaveCount 1
        $packaged | Should -HaveCount 1

        ($yaml | ConvertTo-Csv | Select-Object -First 1) |
            Should -BeExactly '"SourceFile","Path","Surface","Family","OperationId","Summary","Confidence"'
        ($packaged | ConvertTo-Csv | Select-Object -First 1) |
            Should -BeExactly '"source","path","surface","family","operationId","confidence"'

        $yaml[0].SourceFile | Should -BeExactly $spec.FullName
        $yaml[0].Summary | Should -BeExactly 'Mint a downstream bearer token'
        $packaged[0].source | Should -BeExactly 'nodoc-purview-portal'

        $yaml[0].Path | Should -BeExactly '/api/Auth/getToken'
        $yaml[0].Surface | Should -BeExactly 'Portal'
        $yaml[0].Family | Should -BeExactly 'auth'
        $yaml[0].OperationId | Should -BeExactly 'PurviewPortal.Auth.GetToken'
        $yaml[0].Confidence | Should -BeExactly 'high'

        foreach ($property in 'Path', 'Surface', 'Family', 'OperationId', 'Confidence') {
            $packaged[0].$property | Should -BeExactly $yaml[0].$property
        }
    }
}
