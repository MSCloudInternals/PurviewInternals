function Get-PurviewRetentionLabelPolicy {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetRetentionLabelPolicy' -TenantId $TenantId
    $policies = if ($response -and $response.PSObject.Properties.Name -contains 'ResultData') {
        @($response.ResultData)
    }
    else {
        @($response)
    }

    return @(
        $policies | Where-Object {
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
