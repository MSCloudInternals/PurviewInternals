function Get-PurviewAccount {
    <#
    .SYNOPSIS
    Gets the Purview account for the current tenant.

    .EXAMPLE
    Get-PurviewAccount

    Returns the Purview account associated with the active connection.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    $account = Invoke-PurviewRegisteredRoute -Name 'GetPurviewAccountDetail' -TenantId $TenantId
    $provisioning = Invoke-PurviewRegisteredRoute -Name 'GetPurviewAccountProvisioningStatus' -TenantId $TenantId

    return [pscustomobject]@{
        Name                        = $account.name
        FriendlyName                = $account.properties.friendlyName
        Location                    = $account.location
        Type                        = $account.type
        Sku                         = $account.sku
        ProvisioningState           = $account.properties.provisioningState
        PublicNetworkAccess         = $account.properties.publicNetworkAccess
        CreatedAt                   = $account.properties.createdAt
        ProvisionedAccountType      = $provisioning.provisionedAccountType
        AccountLocation             = $provisioning.provisionedAccountProperties.accountLocation
        ServicePlans                = @($provisioning.provisionedAccountProperties.servicePlans)
        EligibleForUpgrade          = $true -eq (ConvertFrom-PurviewBooleanValue $provisioning.isEligibleForUpgrade)
        EligibleForReconcile        = $true -eq (ConvertFrom-PurviewBooleanValue $provisioning.isEligibleForReconcile)
        EligibleForManualReconcile  = $true -eq (ConvertFrom-PurviewBooleanValue $provisioning.isEligibleForManualReconcile)
        EligibleForAutoReconcile    = $true -eq (ConvertFrom-PurviewBooleanValue $provisioning.isEligibleForAutoReconcile)
        EligibleForFreeTier         = $true -eq (ConvertFrom-PurviewBooleanValue $provisioning.isEligibleForFreeTier)
        EligibleForAzureAccountCreation = $true -eq (ConvertFrom-PurviewBooleanValue $provisioning.isEligibleForAzureAccountCreation)
        TenantProperties            = $provisioning.tenantProperties
        SystemData                  = if ($account.systemData) { $account.systemData } else { $provisioning.systemData }
        Raw                         = [pscustomobject]@{
            Account      = $account
            Provisioning = $provisioning
        }
    }
}
