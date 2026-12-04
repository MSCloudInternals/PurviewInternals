function Get-PurviewEndpointDlpAlwaysOnDiagnosticsSetting {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $endpointSettings = Get-PurviewEndpointDlpSetting -TenantId $TenantId

    return ConvertTo-PurviewEndpointDlpAlwaysOnDiagnosticsSetting -EndpointSettings $endpointSettings
}
