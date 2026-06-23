function Get-PurviewAccount {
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
        EligibleForUpgrade          = [bool]$provisioning.isEligibleForUpgrade
        EligibleForReconcile        = [bool]$provisioning.isEligibleForReconcile
        EligibleForManualReconcile  = [bool]$provisioning.isEligibleForManualReconcile
        EligibleForAutoReconcile    = [bool]$provisioning.isEligibleForAutoReconcile
        EligibleForFreeTier         = [bool]$provisioning.isEligibleForFreeTier
        EligibleForAzureAccountCreation = [bool]$provisioning.isEligibleForAzureAccountCreation
        TenantProperties            = $provisioning.tenantProperties
        SystemData                  = if ($account.systemData) { $account.systemData } else { $provisioning.systemData }
        Raw                         = [pscustomobject]@{
            Account      = $account
            Provisioning = $provisioning
        }
    }
}
