function Get-PurviewRetentionLabelPolicy {
    <#
    .SYNOPSIS
    Gets retention label policies from Purview.

    .EXAMPLE
    Get-PurviewRetentionLabelPolicy | Select-Object -First 5

    Shows up to five retention label policies visible to the current account.
    #>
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
            $hasRules = ConvertFrom-PurviewBooleanValue $_.HasRules

            $hasRules -and -not $hasDefaultRuleType
        }
    )
}
