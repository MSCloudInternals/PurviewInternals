function Get-PurviewDlpKeywordDictionaryParameter {
    param(
        [System.Management.Automation.CommandInfo]$Command,

        [System.Collections.IDictionary]$BoundParameters
    )

    $hasFileData = $BoundParameters.ContainsKey('FileData')
    $hasTerms = $BoundParameters.ContainsKey('Terms')
    if ($hasFileData -and $hasTerms) {
        throw 'Specify either -FileData or -Terms.'
    }
    if ($hasFileData -and -not $BoundParameters['FileData'].Length) {
        throw '-FileData must contain at least one byte.'
    }

    $parameters = Get-PurviewComplianceCommandParameter -Command $Command -BoundParameters $BoundParameters
    if ($hasTerms) {
        $keywords = @(foreach ($term in $BoundParameters['Terms']) {
            if (-not [string]::IsNullOrWhiteSpace($term)) {
                $term.Trim()
            }
        })
        if ($keywords.Count -eq 0) {
            throw '-Terms must contain at least one nonblank keyword.'
        }

        $parameters.Remove('Terms')
        $parameters.FileData = [System.Text.Encoding]::UTF8.GetBytes($keywords -join "`n")
    }
    return $parameters
}
