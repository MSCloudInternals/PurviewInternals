function Test-PurviewDlpRulePolicy {
    param(
        [object]$Rule,

        [string]$Policy
    )

    $guid = [guid]::Empty
    $targetIsId = [guid]::TryParse($Policy, [ref]$guid)
    $comparableField = $false
    foreach ($property in 'Policy', 'PolicyId', 'ParentPolicyName', 'ParentPolicyId') {
        $value = [string]$Rule.$property
        if ([string]::IsNullOrWhiteSpace($value)) {
            continue
        }
        if ([string]::Equals($value, $Policy, [StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }

        # A policy GUID and a policy name cannot corroborate each other.
        $valueIsId = [guid]::TryParse($value, [ref]$guid)
        if ($targetIsId -eq $valueIsId -or ($targetIsId -and $property -in 'PolicyId', 'ParentPolicyId')) {
            $comparableField = $true
        }
    }
    return -not $comparableField
}
