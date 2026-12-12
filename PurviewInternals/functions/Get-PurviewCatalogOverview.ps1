function Get-PurviewCatalogOverview {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewCatalogOverview' -TenantId $TenantId -Headers @{
        Referer         = 'https://catalog.prod.ext.web.purview.azure.com/'
        'x-ms-useragent' = 'Purview'
    }

    Assert-PurviewCatalogSearchResponse -Response $response

    return [pscustomobject][ordered]@{
        TotalCount        = [int]$response.'@search.count'
        CountApproximate  = [bool]$response.'@search.count.approximate'
        ReturnedCount     = @($response.value).Count
        ContinuationToken = $response.continuousToken
        Facets            = $response.'@search.facets'
        Results           = @($response.value)
        Raw               = $response
    }
}
