function Test-PurviewRoleGroupPermission {
    <#
    .SYNOPSIS
    Checks role group permission for the current operator.

    .EXAMPLE
    Test-PurviewRoleGroupPermission -Permission Get

    Checks whether the current operator can read role groups.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateSet('Get', 'Set')]
        [string[]]$Permission = @('Get', 'Set'),

        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'Permissions' -TenantId $TenantId
    $route = Get-PurviewRegisteredRoute -Name 'TestPurviewRoleGroupPermission'
    $permissions = foreach ($permissionAction in $Permission) {
        $permissionName = 'microsoft.compliance/RoleGroup/{0}' -f $permissionAction
        $body = [ordered]@{
            Version             = [string]$route.body.Version
            ScopePermissionInfo = [ordered]@{
                Permission          = $permissionName
                PermissionParameters = @()
                ScopeResourceType   = [string]$route.body.ScopePermissionInfo.ScopeResourceType
            }
        }

        $response = Invoke-PurviewRegisteredRoute -Name 'TestPurviewRoleGroupPermission' -Headers $headers -TenantId $TenantId -Body $body
        [pscustomobject][ordered]@{
            PermissionAction = $permissionAction
            Permission       = [string]$response.Permission
            ScopeResourceType = [string]$body.ScopePermissionInfo.ScopeResourceType
            Allowed          = $true -eq (ConvertFrom-PurviewBooleanValue $response.Allowed)
            BlockReason      = [string]$response.BlockReason
            ScopeInfos       = @($response.ScopeInfos)
            RestrictionInfos = @($response.RestrictionInfos)
            Raw              = $response
        }
    }

    return @($permissions)
}
