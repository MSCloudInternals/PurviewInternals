function Get-PurviewRetentionLabelPolicy {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetRetentionLabelPolicy' -TenantId $TenantId
    if ($null -eq $response) {
        return
    }

    $properties = if ($response -is [System.Collections.IDictionary]) {
        $response.psbase.Keys
    }
    else {
        $response.PSObject.Properties.Name
    }
    $policies = if ('ResultData' -in $properties) {
        $response.ResultData
    }
    else {
        $response
    }

    return @(
        $policies | Where-Object {
            if ($null -eq $_) { return $false }

            $ruleTypes = @($_.RetentionRuleTypes)
            $hasDefaultRuleType = @($ruleTypes | Where-Object { [string]$_ -eq 'Default' }).Count -gt 0
            $hasRules = $false

            if ($_.PSObject.Properties.Name -contains 'HasRules') {
                $hasRules = [bool]$_.HasRules
            }

            $hasRules -and -not $hasDefaultRuleType
        }
    )
}
