function Get-PurviewAccountPermission {
    <#
    .SYNOPSIS
    Gets account permissions from Purview.

    .EXAMPLE
    Get-PurviewAccountPermission -AllowedOnly

    Lists only account actions granted to the current operator.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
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

    $response = Invoke-PurviewServiceRequest -Method Post -PreserveJsonArray -Path ([string]$route.path) -TenantId $TenantId -Body $requestedActions -ContentType ([string]$route.contentType) -Headers @{
        'x-clientpage'      = $ClientPage
        'x-tabvisible'      = 'visible'
        'x-clientpkgversion' = ''
    }

    if ($response.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject] -or
        $null -ne $response.error -or $null -ne $response.ErrorData -or
        -not [string]::IsNullOrWhiteSpace([string]$response.ErrorMessage)) {
        throw 'Purview returned an invalid account permission response.'
    }

    $permissions = foreach ($permissionAction in $requestedActions) {
        $permission = $response.PSObject.Properties[$permissionAction]
        if ($null -ne $permission -and $permission.Value.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject]) {
            throw 'Purview returned an invalid entry in the account permission response.'
        }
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
