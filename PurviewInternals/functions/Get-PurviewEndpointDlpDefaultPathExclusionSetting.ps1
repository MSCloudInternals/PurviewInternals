function Get-PurviewEndpointDlpDefaultPathExclusionSetting {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Windows', 'Mac')]
        [string]$Platform,

        [string]$TenantId
    )

    $platformMetadata = Resolve-PurviewEndpointDlpPathExclusionPlatform -Platform $Platform
    $endpointSettings = Get-PurviewEndpointDlpSetting -TenantId $TenantId
    return ConvertTo-PurviewEndpointDlpDefaultPathExclusionSetting -EndpointSettings $endpointSettings -PlatformMetadata $platformMetadata
}
