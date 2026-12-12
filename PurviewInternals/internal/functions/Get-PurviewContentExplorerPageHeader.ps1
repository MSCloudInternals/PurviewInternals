function Get-PurviewContentExplorerPageHeader {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [string]$TenantId
    )

    $referer = '/informationprotection/dataclassification/contentexplorer?tid={0}' -f [uri]::EscapeDataString($TenantId)
    return Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath $referer -ClientPage 'dataclassificationcontentexplorer@mip'
}
