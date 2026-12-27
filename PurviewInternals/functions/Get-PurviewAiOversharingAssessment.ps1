function Get-PurviewAiOversharingAssessment {
    <#
    .SYNOPSIS
    Gets AI oversharing assessments from Purview.

    .EXAMPLE
    Get-PurviewAiOversharingAssessment

    Returns the current AI oversharing assessment for the connected tenant.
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
