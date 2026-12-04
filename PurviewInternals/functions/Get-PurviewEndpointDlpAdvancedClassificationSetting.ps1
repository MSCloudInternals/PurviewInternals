function Get-PurviewEndpointDlpAdvancedClassificationSetting {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $endpointSettings = Get-PurviewEndpointDlpSetting -TenantId $TenantId

    return ConvertTo-PurviewEndpointDlpAdvancedClassificationSetting -EndpointSettings $endpointSettings
}
