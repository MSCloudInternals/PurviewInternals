function Get-PurviewAiOversharingAssessment {
    <#
    .SYNOPSIS
    Gets AI oversharing assessments from Purview.

    .EXAMPLE
    Get-PurviewAiOversharingAssessment

    Retrieves the latest assessment of data exposed through oversharing.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetAiOversharingAssessment' -TenantId $TenantId -PreserveJsonArray
    Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetAiOversharingAssessment'
}
