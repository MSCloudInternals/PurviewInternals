Describe 'Get-PurviewNodocSpecCandidate' {
    It 'normalizes candidate routes from YAML inventory files' {
        $results = Get-PurviewNodocSpecCandidate -SpecPath (Join-Path $PSScriptRoot '..\assets\sample-spec.yml')

        $results | Should -HaveCount 2
        ($results | Where-Object Path -eq '/api/Auth/getToken').OperationId | Should -Be 'PurviewPortal.Auth.GetToken'
        ($results | Where-Object Path -eq '/api/Auth/getToken').Confidence | Should -Be 'high'
        ($results | Where-Object Path -eq '/di/find/DlpCompliancePolicy').Surface | Should -Be 'Proxy'
    }
}
