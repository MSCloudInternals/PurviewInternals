function Get-PurviewCatalogOverview {
    <#
    .SYNOPSIS
    Gets catalog overview from Purview.

    .EXAMPLE
    Get-PurviewCatalogOverview | Select-Object TotalCount, ReturnedCount, CountApproximate

    Compares the size of the returned sample with the estimated catalog size.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewCatalogOverview' -PreserveJsonArray -TenantId $TenantId -Headers @{
        Referer         = 'https://catalog.prod.ext.web.purview.azure.com/'
        'x-ms-useragent' = 'Purview'
    }

    Assert-PurviewCatalogSearchResponse -Response $response

    return [pscustomobject][ordered]@{
        TotalCount        = ConvertFrom-PurviewIntegerValue $response.'@search.count'
        CountApproximate  = $true -eq (ConvertFrom-PurviewBooleanValue $response.'@search.count.approximate')
        ReturnedCount     = @($response.value).Count
        ContinuationToken = $response.continuousToken
        Facets            = $response.'@search.facets'
        Results           = @($response.value)
        Raw               = $response
    }
}
