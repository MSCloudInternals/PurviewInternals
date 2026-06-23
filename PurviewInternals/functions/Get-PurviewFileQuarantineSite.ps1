function Get-PurviewFileQuarantineSite {
    [CmdletBinding()]
    [OutputType([object[]])]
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

    function Resolve-PurviewFileQuarantineSiteNextLink {
        param(
            [Parameter(Mandatory)]
            [string]$NextLink
        )

        if ($NextLink -match '^https://graph\.microsoft\.com/') {
            return $NextLink -replace '^https://graph\.microsoft\.com', 'https://purview.microsoft.com/apiproxy/msgraph'
        }

        return $NextLink
    }

    $headers = Get-PurviewFileQuarantinePageHeader -TenantId $TenantId
    $placeholderValues = @{
        EncodedSiteSearch = [uri]::EscapeDataString([string]$Search)
        SiteTop           = [string]$Top
    }

    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewFileQuarantineSite' -Headers $headers -TenantId $TenantId -PlaceholderValues $placeholderValues
    $sites = @()

    while ($null -ne $response) {
        if ($response.PSObject.Properties.Name -contains 'value') {
            $sites += @($response.value)
        }
        else {
            $sites += @($response)
        }

        $nextLink = if ($response.PSObject.Properties.Name -contains '@odata.nextLink') {
            [string]$response.'@odata.nextLink'
        }
        else {
            $null
        }

        if ([string]::IsNullOrWhiteSpace($nextLink)) {
            break
        }

        $response = Invoke-PurviewProxyRequest -Uri (Resolve-PurviewFileQuarantineSiteNextLink -NextLink $nextLink) -Method Get -Headers $headers -TenantId $TenantId
    }

    $output = @($sites | ForEach-Object { ConvertTo-PurviewFileQuarantineSiteRecord -Site $_ })

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.DisplayName -like $Name })
    }

    if (-not [string]::IsNullOrWhiteSpace($Id)) {
        $output = @($output | Where-Object { $_.Id -eq $Id })
    }

    return @($output)
}
