function Get-PurviewEndpointDlpAlwaysOnDiagnosticsSetting {
    <#
    .SYNOPSIS
    Gets Endpoint DLP always-on diagnostics settings from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpAlwaysOnDiagnosticsSetting

    Shows how long diagnostics are retained and the storage limit per device.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $endpointSettings = Get-PurviewEndpointDlpSetting -TenantId $TenantId

    return ConvertTo-PurviewEndpointDlpAlwaysOnDiagnosticsSetting -EndpointSettings $endpointSettings
}
