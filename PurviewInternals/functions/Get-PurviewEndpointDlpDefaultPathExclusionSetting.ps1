function Get-PurviewEndpointDlpDefaultPathExclusionSetting {
    <#
    .SYNOPSIS
    Gets Endpoint DLP default path exclusion settings from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpDefaultPathExclusionSetting -Platform Windows

    Reports whether the built-in Windows path exclusions are enabled.
    #>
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
