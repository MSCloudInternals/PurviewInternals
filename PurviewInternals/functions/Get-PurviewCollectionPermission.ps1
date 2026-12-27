function Get-PurviewCollectionPermission {
    <#
    .SYNOPSIS
    Gets collection permissions from Purview.

    .EXAMPLE
    Get-PurviewCollectionPermission

    Returns the current collection permissions for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string[]]$CollectionId = @('root'),

        [string]$Action,

        [string]$TenantId
    )

    $route = Get-PurviewRegisteredRoute -Name 'GetPurviewCollectionPermission'
    $requestedCollections = @($CollectionId | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

    if ($requestedCollections.Count -eq 0) {
        throw 'Specify at least one non-empty collection ID.'
    }

    $response = Invoke-PurviewServiceRequest -Method Post -Path ([string]$route.path) -TenantId $TenantId -Body $requestedCollections -ContentType ([string]$route.contentType) -Headers @{
        Referer = 'https://hub.prod.ext.web.purview.azure.com/'
    }

    $permissions = foreach ($id in $requestedCollections) {
        $collectionPermission = $response.PSObject.Properties[$id]
        if ($null -eq $collectionPermission) {
            continue
        }

        foreach ($permissionAction in @($collectionPermission.Value)) {
            [pscustomobject]@{
                CollectionId = $id
                Action       = [string]$permissionAction
            }
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Action)) {
        return @($permissions | Where-Object { $_.Action -like $Action })
    }

    return @($permissions)
}
