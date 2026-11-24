function Get-PurviewEDiscoveryCase {
    <#
    .SYNOPSIS
    Lists or filters the eDiscovery cases returned by Purview.

    .DESCRIPTION
    Reads the existing eDiscovery case list once. Filters apply locally to
    the returned records. The command preserves the case fields and order.

    .PARAMETER Name
    Matches the display name using a PowerShell wildcard pattern.

    .PARAMETER Status
    Matches the returned lifecycle status exactly, ignoring case.

    .PARAMETER Id
    Matches the returned case ID exactly, ignoring case.

    .EXAMPLE
    Get-PurviewEDiscoveryCase -Name 'Matter*' -Status Active |
        Select-Object id, displayName, status, caseType
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [string]$TenantId,

        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [ValidateNotNullOrEmpty()]
        [string]$Status,

        [ValidateNotNullOrEmpty()]
        [string]$Id
    )

    $headers = Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath '/settings/application-settings/ediscovery' -ClientPage '/settings/application-settings/ediscovery'
    $response = Invoke-PurviewRegisteredRoute -Name 'GetEDiscoveryCase' -Headers $headers -TenantId $TenantId

    $cases = @(
        if ($response -and $response.PSObject.Properties['value']) {
            $response.value
        }
        else {
            $response
        }
    )

    if ($PSBoundParameters.ContainsKey('Name')) {
        $cases = @($cases | Where-Object displayName -Like $Name)
    }
    if ($PSBoundParameters.ContainsKey('Status')) {
        $cases = @($cases | Where-Object status -EQ $Status)
    }
    if ($PSBoundParameters.ContainsKey('Id')) {
        $cases = @($cases | Where-Object id -EQ $Id)
    }

    return $cases
}
