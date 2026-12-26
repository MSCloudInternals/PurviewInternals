function Get-PurviewDirectoryRole {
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
