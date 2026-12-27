function Get-PurviewEndpointDlpAdvancedClassificationSetting {
    <#
    .SYNOPSIS
    Gets Endpoint DLP advanced classification settings from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpAdvancedClassificationSetting

    Returns the current Endpoint DLP advanced classification setting for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $endpointSettings = Get-PurviewEndpointDlpSetting -TenantId $TenantId

    return ConvertTo-PurviewEndpointDlpAdvancedClassificationSetting -EndpointSettings $endpointSettings
}
