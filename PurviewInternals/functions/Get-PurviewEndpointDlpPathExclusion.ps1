function Get-PurviewEndpointDlpPathExclusion {
    <#
    .SYNOPSIS
    Gets Endpoint DLP path exclusions from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpPathExclusion -Platform Windows

    Lists custom Windows path exclusions for review.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Windows', 'Mac')]
        [string]$Platform,

        [string]$Path,

        [string]$TenantId
    )

    $platformMetadata = Resolve-PurviewEndpointDlpPathExclusionPlatform -Platform $Platform
    $setting = Get-PurviewEndpointDlpSetting -TenantId $TenantId
    $output = @(ConvertTo-PurviewEndpointDlpPathExclusion -Setting $setting -PlatformMetadata $platformMetadata)

    if (-not [string]::IsNullOrWhiteSpace($Path)) {
        $output = @($output | Where-Object {
                if ($platformMetadata.CaseSensitive) {
                    $_.Path -clike $Path
                }
                else {
                    $_.Path -like $Path
                }
            })
    }

    return @($output)
}
