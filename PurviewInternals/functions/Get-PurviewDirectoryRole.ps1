function Get-PurviewDirectoryRole {
    <#
    .SYNOPSIS
    Gets directory roles from Purview.

    .EXAMPLE
    Get-PurviewDirectoryRole -DisplayName 'Compliance Administrator'

    Finds the directory role by display name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$DisplayName,

        [string]$TenantId,

        [switch]$Raw
    )

    $headers = Get-PurviewPageHeader -Page 'Permissions' -TenantId $TenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewDirectoryRole' -Headers $headers -TenantId $TenantId -PreserveJsonArray
    $roles = Resolve-PurviewGraphCollection -Response $response -Collection 'directoryRoles' -Headers $headers -TenantId $TenantId
    foreach ($role in $roles) {
        if ($DisplayName -and $role.displayName -notlike $DisplayName) { continue }
        if ($Raw) {
            $role
            continue
        }

        [pscustomobject][ordered]@{
            Id             = $role.id
            DisplayName    = $role.displayName
            Description    = $role.description
            RoleTemplateId = $role.roleTemplateId
            Raw            = $role
        }
    }
}
