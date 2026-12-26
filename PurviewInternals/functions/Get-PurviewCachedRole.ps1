function Get-PurviewCachedRole {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [switch]$RefreshCache
    )

    $queryValue = if ($RefreshCache) { 'true' } else { 'false' }
    $response = Invoke-PurviewPortalRequest -Path "/api/v2/auth/GetCachedRoles?refreshCache=$queryValue"

    if ([string]::IsNullOrWhiteSpace($Name)) {
        return $response
    }

    return [pscustomobject]@{
        Name    = $Name
        Present = ($response.cachedRoles.PSObject.Properties.Name -contains $Name -and (ConvertFrom-PurviewBooleanValue $response.cachedRoles.$Name))
    }
}
