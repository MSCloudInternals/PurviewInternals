function Get-PurviewForAISetting {
    <#
    .SYNOPSIS
    Gets the tenant settings for Purview AI features.

    .EXAMPLE
    Get-PurviewForAISetting

    Returns the current configuration for AI features.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewForAISetting' -TenantId $TenantId -PreserveJsonArray
    Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetPurviewForAISetting'
}
