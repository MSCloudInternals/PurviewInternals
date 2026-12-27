function Get-PurviewSubscribedSku {
    <#
    .SYNOPSIS
    Gets subscribed SKUs from Purview.

    .EXAMPLE
    Get-PurviewSubscribedSku

    Returns the current subscribed SKU for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$SkuPartNumber,

        [string]$TenantId,

        [switch]$Raw
    )

    $headers = Get-PurviewPageHeader -Page 'Home' -TenantId $TenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewSubscribedSku' -Headers $headers -TenantId $TenantId -PreserveJsonArray
    $skus = Resolve-PurviewGraphCollection -Response $response -Collection 'subscribedSkus' -Headers $headers -TenantId $TenantId
    foreach ($sku in $skus) {
        if ($SkuPartNumber -and $sku.skuPartNumber -notlike $SkuPartNumber) { continue }
        if ($Raw) {
            $sku
            continue
        }

        [pscustomobject][ordered]@{
            Id                  = $sku.id
            SkuId               = $sku.skuId
            SkuPartNumber       = $sku.skuPartNumber
            CapabilityStatus    = $sku.capabilityStatus
            ConsumedUnits       = ConvertFrom-PurviewIntegerValue $sku.consumedUnits
            PrepaidEnabledUnits = ConvertFrom-PurviewIntegerValue $sku.prepaidUnits.enabled
            AppliesTo           = $sku.appliesTo
            Raw                 = $sku
        }
    }
}
