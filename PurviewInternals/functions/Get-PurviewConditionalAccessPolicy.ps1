function Get-PurviewConditionalAccessPolicy {
    <#
    .SYNOPSIS
    Gets Conditional Access policies from Purview.

    .EXAMPLE
    Get-PurviewConditionalAccessPolicy | Select-Object -First 5

    Shows up to five Conditional Access policies visible to the current account.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$DisplayName,

        [ValidateSet('enabled', 'disabled', 'enabledForReportingButNotEnforced')]
        [string]$State,

        [string]$TenantId,

        [switch]$Raw
    )

    $headers = Get-PurviewPageHeader -Page 'Permissions' -TenantId $TenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewConditionalAccessPolicy' -Headers $headers -TenantId $TenantId -PreserveJsonArray
    $policies = Resolve-PurviewGraphCollection -Response $response -Collection 'identity/conditionalAccess/policies' -Headers $headers -TenantId $TenantId
    foreach ($policy in $policies) {
        if ($DisplayName -and $policy.displayName -notlike $DisplayName) { continue }
        if ($State -and $State -ne $policy.state) { continue }
        if ($Raw) {
            $policy
            continue
        }

        [pscustomobject][ordered]@{
            Id               = $policy.id
            DisplayName      = $policy.displayName
            State            = $policy.state
            CreatedDateTime  = ConvertFrom-PurviewDateTimeValue $policy.createdDateTime
            ModifiedDateTime = ConvertFrom-PurviewDateTimeValue $policy.modifiedDateTime
            Raw              = $policy
        }
    }
}
