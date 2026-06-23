function ConvertTo-PurviewInsiderRiskPolicyScoringRecord {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        $ScoringDefault
    )

    return [pscustomobject][ordered]@{
        Scenario                                 = [string]$ScoringDefault.scenario
        TriggerGroupingCategoryCount             = @($ScoringDefault.triggerGroupingCategories).Count
        IndicatorGroupingCategoryCount           = @($ScoringDefault.indicatorGroupingCategories).Count
        ExtensibleIndicatorGroupingCategoryCount = @($ScoringDefault.extensibleIndicatorGroupingCategories).Count
        ExtensibleTriggerGroupingCategoryCount   = @($ScoringDefault.extensibleTriggerGroupingCategories).Count
        Raw                                      = $ScoringDefault
    }
}
