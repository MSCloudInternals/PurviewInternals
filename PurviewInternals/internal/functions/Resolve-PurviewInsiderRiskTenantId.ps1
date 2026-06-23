function Resolve-PurviewInsiderRiskTenantId {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string]$RequestedTenantId
    )

    if (-not [string]::IsNullOrWhiteSpace($RequestedTenantId)) {
        return $RequestedTenantId
    }

    $connection = Get-PurviewConnection
    if ($connection -and $connection.PSObject.Properties['TenantId'] -and -not [string]::IsNullOrWhiteSpace([string]$connection.TenantId)) {
        return [string]$connection.TenantId
    }

    throw 'A TenantId is required for Insider Risk settings when no active Purview connection is available.'
}
