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
    $response = Invoke-PurviewRegisteredRoute -Name 'GetEDiscoveryRoleMapping' -Headers $headers -TenantId $TenantId `
        -RequireHttp200 -ValidateJsonMemberNames -PreserveJsonArray -PreserveJsonDateStrings

    $failure = 'Invalid eDiscovery role mapping response.'
    if ($response -isnot [array]) { throw $failure }
    Assert-PurviewObjectCollection -Records $response -Field 'role mappings'

    $output = foreach ($mapping in $response) {
        $roleGroups = $mapping.roleGroups
        if ($roleGroups -isnot [array] -or $mapping.displayName -isnot [string] -or
            [string]::IsNullOrWhiteSpace($mapping.displayName) -or $mapping.roleIdentifier.roleType -isnot [string] -or
            [string]::IsNullOrWhiteSpace($mapping.roleIdentifier.roleType)) {
            throw $failure
        }
        $identifiers = (, $mapping.roleIdentifier) + $roleGroups
        Assert-PurviewObjectCollection -Records $identifiers -Field 'role identifiers'
        foreach ($identifier in $identifiers) {
            if ($identifier.name -isnot [string] -or [string]::IsNullOrWhiteSpace($identifier.name) -or
                $identifier.roleId -isnot [string] -or [string]::IsNullOrWhiteSpace($identifier.roleId)) {
                throw $failure
            }
        }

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
