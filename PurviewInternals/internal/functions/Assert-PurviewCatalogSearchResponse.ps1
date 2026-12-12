function Assert-PurviewCatalogSearchResponse {
    param($Response)

    if ($Response.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject] -or
        $Response.value -isnot [array] -or $null -ne $Response.error -or $null -ne $Response.ErrorData) {
        throw 'Purview returned an invalid Catalog search response.'
    }
}
