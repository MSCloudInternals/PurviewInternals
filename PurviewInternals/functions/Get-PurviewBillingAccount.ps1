function Get-PurviewBillingAccount {
    <#
    .SYNOPSIS
    Gets billing accounts from Purview.

    .EXAMPLE
    Get-PurviewBillingAccount

    Returns the current billing account for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([object], [object[]])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetBillingAccount' -TenantId $TenantId -PreserveJsonArray

    if ($Raw) {
        return ,$response
    }

    $response | Where-Object { $null -ne $_ }
}
