function Get-PurviewEndpointDlpCloudServiceDomain {
    <#
    .SYNOPSIS
    Gets Endpoint DLP cloud service domains from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpCloudServiceDomain -Domain 'files.example.com'

    Looks up a cloud service domain and its restriction mode.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Domain,

        [string]$TenantId
    )

    $setting = Get-PurviewEndpointDlpSetting -TenantId $TenantId
    $restrictionMode = $setting.CloudAppMode

    $output = foreach ($entry in @($setting.CloudAppRestrictionList)) {
        $resolvedDomain = $null
        if ($entry -is [string] -or $entry -is [ValueType]) {
            $resolvedDomain = [string]$entry
        }
        else {
            $resolvedDomain = Resolve-PurviewCloudServiceDomain -Value $entry
            if ([string]::IsNullOrWhiteSpace($resolvedDomain)) {
                $resolvedDomain = ($entry | ConvertTo-Json -Depth 20 -Compress)
            }
        }

        [pscustomobject][ordered]@{
            ServiceDomain   = $resolvedDomain
            RestrictionMode = if (-not [string]::IsNullOrWhiteSpace([string]$restrictionMode)) { [string]$restrictionMode } else { $null }
            Raw             = $entry
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Domain)) {
        $output = @($output | Where-Object { $_.ServiceDomain -like $Domain })
    }

    return @($output)
}
