function Get-PurviewEDiscoveryRoleMapping {
    <#
    .SYNOPSIS
    Gets eDiscovery role mappings from Purview.

    .EXAMPLE
    Get-PurviewEDiscoveryRoleMapping -Name 'Case Management'

    Returns matching eDiscovery role mappings for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$TenantId
    )

    $headers = Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath '/settings/application-settings/ediscovery' -ClientPage '/settings/application-settings/ediscovery'
    $response = @(Invoke-PurviewRegisteredRoute -Name 'GetEDiscoveryRoleMapping' -Headers $headers -TenantId $TenantId)

    $output = foreach ($mapping in $response) {
        $roleGroups = @($mapping.roleGroups)
        [pscustomobject][ordered]@{
            DisplayName    = $mapping.displayName
            RoleType       = $mapping.roleIdentifier.roleType
            RoleName       = $mapping.roleIdentifier.name
            RoleId         = $mapping.roleIdentifier.roleId
            RoleGroupNames = @($roleGroups | ForEach-Object { $_.name })
            RoleGroupIds   = @($roleGroups | ForEach-Object { $_.roleId })
            RoleGroupCount = $roleGroups.Count
            RoleGroups     = $roleGroups
        }
    }

    if ([string]::IsNullOrWhiteSpace($Name)) {
        return @($output)
    }

    return @(
        $output | Where-Object {
            $_.DisplayName -like $Name -or
            $_.RoleName -like $Name -or
            @($_.RoleGroupNames | Where-Object { $_ -like $Name }).Count -gt 0
        }
    )
}
