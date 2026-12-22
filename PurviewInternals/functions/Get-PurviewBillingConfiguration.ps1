function Get-PurviewBillingConfiguration {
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
