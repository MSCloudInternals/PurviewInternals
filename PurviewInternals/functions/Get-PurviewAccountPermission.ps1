function Get-PurviewAccountPermission {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [string[]]$Action,

        [ValidateSet('/settings/account', '/settings/application-settings/dataconnectors')]
        [string]$ClientPage = '/settings/account',

        [switch]$AllowedOnly,

        [string]$TenantId
    )

    $route = Get-PurviewRegisteredRoute -Name 'GetPurviewAccountPermission'
    [string[]]$requestedActions = if ($PSBoundParameters.ContainsKey('Action') -and $Action.Count -gt 0) {
        @($Action)
    }
    else {
        @($route.body)
    }

    $response = Invoke-PurviewServiceRequest -Method Post -Path ([string]$route.path) -TenantId $TenantId -Body $requestedActions -ContentType ([string]$route.contentType) -Headers @{
        'x-clientpage'      = $ClientPage
        'x-tabvisible'      = 'visible'
        'x-clientpkgversion' = ''
    }

    $permissions = foreach ($permissionAction in $requestedActions) {
        $permission = $response.PSObject.Properties[$permissionAction]
        [pscustomobject]@{
            Action        = $permissionAction
            Allowed       = ($null -ne $permission)
            AccessType    = if ($permission) { [string]$permission.Value.type } else { $null }
            ContainerType = if ($permission) { [string]$permission.Value.containerType } else { $null }
        }
    }

    if ($AllowedOnly) {
        return @($permissions | Where-Object Allowed)
    }

    return @($permissions)
}
