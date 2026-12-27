function Get-PurviewEndpointDlpAlwaysOnDiagnosticsSetting {
    <#
    .SYNOPSIS
    Gets Endpoint DLP always-on diagnostics settings from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpAlwaysOnDiagnosticsSetting

    Returns the current Endpoint DLP always-on diagnostics setting for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $endpointSettings = Get-PurviewEndpointDlpSetting -TenantId $TenantId

    return ConvertTo-PurviewEndpointDlpAlwaysOnDiagnosticsSetting -EndpointSettings $endpointSettings
}
