function Test-PurviewAdministrativeUnitPermission {
    <#
    .SYNOPSIS
    Checks administrative unit permission for the current operator.

    .EXAMPLE
    Test-PurviewAdministrativeUnitPermission

    Reports administrative unit permission for the connected account.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'AdministrativeUnit' -TenantId $TenantId
    $route = Get-PurviewRegisteredRoute -Name 'TestPurviewRoleGroupPermission'
    $body = [ordered]@{
        Version             = [string]$route.body.Version
        ScopePermissionInfo = [ordered]@{
            Permission           = 'microsoft.compliance/AdministrativeUnitExtension/Get'
            PermissionParameters = @()
            ScopeResourceType    = [string]$route.body.ScopePermissionInfo.ScopeResourceType
        }
    }
    $response = Invoke-PurviewProxyRequest -Path $route.path -Method $route.method -Headers $headers -ContentType $route.contentType -TenantId $TenantId -Body $body

    return [pscustomobject][ordered]@{
        Permission        = [string]$response.Permission
        ScopeResourceType = [string]$body.ScopePermissionInfo.ScopeResourceType
        Allowed           = $true -eq (ConvertFrom-PurviewBooleanValue $response.Allowed)
        BlockReason       = [string]$response.BlockReason
        ScopeInfos        = @($response.ScopeInfos)
        RestrictionInfos  = @($response.RestrictionInfos)
        Raw               = $response
    }
}
