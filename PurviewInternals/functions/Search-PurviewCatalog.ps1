function Search-PurviewCatalog {
    <#
    .SYNOPSIS
    Searches the Purview catalog by keyword.

    .EXAMPLE
    Search-PurviewCatalog -Keyword 'invoice' -Limit 10

    Returns up to ten catalog matches for the search term.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [string]$Keyword,

        [ValidateRange(1, 1000)]
        [int]$Limit = 25,

        [ValidateRange(0, 100000)]
        [int]$Offset = 0,

        [string]$TenantId
    )

    $route = Get-PurviewRegisteredRoute -Name 'SearchPurviewCatalog'
    $requestBody = @{
        keywords              = $Keyword
        filter                = $route.body.filter
        limit                 = $Limit
        offset                = $Offset
        facets                = @($route.body.facets)
        enableRankingFunction = [bool]$route.body.enableRankingFunction
    }

    $response = Invoke-PurviewServiceRequest -Method Post -PreserveJsonArray -Path ([string]$route.path) -TenantId $TenantId -Body $requestBody -ContentType ([string]$route.contentType) -Headers @{
        Referer         = 'https://catalog.prod.ext.web.purview.azure.com/'
        'x-ms-useragent' = 'Purview'
    }

    Assert-PurviewCatalogSearchResponse -Response $response

    return [pscustomobject][ordered]@{
        Keyword            = $Keyword
        Limit              = $Limit
        Offset             = $Offset
        TotalCount         = ConvertFrom-PurviewIntegerValue $response.'@search.count'
        CountApproximate   = $true -eq (ConvertFrom-PurviewBooleanValue $response.'@search.count.approximate')
        ReturnedCount      = @($response.value).Count
        ContinuationToken  = $response.continuousToken
        Facets             = $response.'@search.facets'
        Results            = @($response.value)
        Raw                = $response
    }
}
