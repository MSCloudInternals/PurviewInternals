function Test-PurviewDlpRulePolicy {
    param(
        [object]$Rule,

        [string]$Policy,

        [object[]]$WriteRecords
    )

    $guid = [guid]::Empty
    $targetIsId = [guid]::TryParse($Policy, [ref]$guid)
    $comparableField = $false
    $targetMatches = $false
    foreach ($property in 'Policy', 'PolicyId', 'PolicyGuid', 'PolicyName', 'ParentPolicyId', 'ParentPolicyName') {
        $value = [string]$Rule.$property
        if ([string]::IsNullOrWhiteSpace($value)) {
            continue
        }
        $valueIsId = [guid]::TryParse($value, [ref]$guid)
        foreach ($writeRecord in $WriteRecords) {
            $writtenValue = [string]$writeRecord.$property
            if ([string]::IsNullOrWhiteSpace($writtenValue)) {
                continue
            }
            if ($property -eq 'Policy' -and $valueIsId -ne [guid]::TryParse($writtenValue, [ref]$guid)) {
                continue
            }
            if (-not [string]::Equals($value, $writtenValue, [StringComparison]::OrdinalIgnoreCase)) {
                return $false
            }
        }

        if (-not $Policy) {
            continue
        }
        if ([string]::Equals($value, $Policy, [StringComparison]::OrdinalIgnoreCase)) {
            $targetMatches = $true
        }

        # A policy GUID and a policy name cannot corroborate each other.
        if ($targetIsId -eq $valueIsId -or ($targetIsId -and $property -in 'PolicyId', 'PolicyGuid', 'ParentPolicyId')) {
            $comparableField = $true
        }
    }
    return $targetMatches -or -not $comparableField
}
