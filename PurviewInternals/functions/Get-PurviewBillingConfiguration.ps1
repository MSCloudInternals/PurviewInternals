function Get-PurviewBillingConfiguration {
    <#
    .SYNOPSIS
    Gets billing configuration from Purview.

    .EXAMPLE
    Get-PurviewBillingConfiguration

    Shows the billing configuration visible to the connected account.
    #>
    [CmdletBinding()]
    [OutputType([object], [object[]])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetBillingConfiguration' -TenantId $TenantId -PreserveJsonArray

    if ($Raw) {
        return ,$response
    }

    $response | Where-Object { $null -ne $_ }
}
