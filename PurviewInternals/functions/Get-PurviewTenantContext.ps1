function Get-PurviewTenantContext {
    <#
    .SYNOPSIS
    Gets tenant context from Purview.

    .EXAMPLE
    Get-PurviewTenantContext

    Returns the environment and organization context of the active portal connection.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetTenantContext' -TenantId $TenantId
    if (Test-PurviewComplianceAdminError -Response $response) {
        throw 'Purview reported an error for GetTenantContext.'
    }
    return $response
}
