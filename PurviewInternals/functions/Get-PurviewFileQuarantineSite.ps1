function Get-PurviewFileQuarantineSite {
    <#
    .SYNOPSIS
    Gets file quarantine sites from Purview.

    .EXAMPLE
    Get-PurviewFileQuarantineSite -Name 'Review queue'

    Returns matching file quarantine sites for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Search,

        [ValidateRange(1, 999)]
        [int]$Top = 50,

        [string]$Name,

        [string]$Id,

        [string]$TenantId
    )

    function ConvertTo-PurviewFileQuarantineSiteRecord {
        param(
            [Parameter(Mandatory)]
            $Site
        )

        return [pscustomobject][ordered]@{
            DisplayName    = [string]$Site.displayName
            Id             = [string]$Site.id
            WebUrl         = [string]$Site.webUrl
            HostName       = if ($Site.siteCollection -and $Site.siteCollection.PSObject.Properties.Name -contains 'hostname') { [string]$Site.siteCollection.hostname } else { $null }
            SiteCollection = if ($Site.siteCollection) { $Site.siteCollection } else { $null }
            Raw            = $Site
        }
    }

    $headers = Get-PurviewPageHeader -Page 'FileQuarantine' -TenantId $TenantId
    $placeholderValues = @{
        EncodedSiteSearch = [uri]::EscapeDataString([string]$Search)
        SiteTop           = [string]$Top
    }

    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewFileQuarantineSite' -Headers $headers -TenantId $TenantId -PlaceholderValues $placeholderValues
    $sites = @(Resolve-PurviewGraphCollection -Collection 'sites' -Response $response -Headers $headers -TenantId $TenantId)

    $output = @($sites | ForEach-Object { ConvertTo-PurviewFileQuarantineSiteRecord -Site $_ })

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.DisplayName -like $Name })
    }

    if (-not [string]::IsNullOrWhiteSpace($Id)) {
        $output = @($output | Where-Object { $_.Id -eq $Id })
    }

    return @($output)
}
