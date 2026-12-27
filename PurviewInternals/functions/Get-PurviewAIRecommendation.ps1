function Get-PurviewAIRecommendation {
    <#
    .SYNOPSIS
    Gets AI recommendations from Purview.

    .EXAMPLE
    Get-PurviewAIRecommendation | Select-Object -First 5

    Shows up to five AI recommendations for the default time range.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateSet('All', 'Oversharing', 'Compliance', 'DataLeak')]
        [string]$Scenario = 'All',

        [datetime]$StartTime,

        [datetime]$EndTime,

        [string]$TenantId
    )

    $resolvedEndTime = if ($PSBoundParameters.ContainsKey('EndTime')) {
        $EndTime.ToUniversalTime()
    }
    else {
        (Get-Date).ToUniversalTime()
    }

    $resolvedStartTime = if ($PSBoundParameters.ContainsKey('StartTime')) {
        $StartTime.ToUniversalTime()
    }
    else {
        $resolvedEndTime.AddDays(-31)
    }

    if ($resolvedStartTime -ge $resolvedEndTime) {
        throw 'StartTime must be earlier than EndTime.'
    }

    $placeholderValues = @{
        RecommendationStartTime                 = $resolvedStartTime.ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [System.Globalization.CultureInfo]::InvariantCulture)
        EncodedRecommendationStartTime          = [uri]::EscapeDataString($resolvedStartTime.ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [System.Globalization.CultureInfo]::InvariantCulture))
        RecommendationEndTime                   = $resolvedEndTime.ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [System.Globalization.CultureInfo]::InvariantCulture)
        EncodedRecommendationEndTime            = [uri]::EscapeDataString($resolvedEndTime.ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [System.Globalization.CultureInfo]::InvariantCulture))
        EncodedPurviewForAIOversharingFilter    = [uri]::EscapeDataString("PurviewAIScenario eq 'P4AIAdhocQuery13' and appCategories eq 'Copilot' and appIdentities eq 'Copilot.MicrosoftCopilot,Copilot.M365Copilot'")
        EncodedPurviewForAIComplianceFilter     = [uri]::EscapeDataString("PurviewAIScenario eq 'P4AIAdhocQuery14' and HostNames eq '' and SensitiveInfoTypes eq 'None'")
        EncodedPurviewForAIDataLeakFilter       = [uri]::EscapeDataString("PurviewAIScenario eq 'P4AIAdhocQuery15' and HostNames eq '' and SensitiveInfoTypes eq 'None'")
    }

    $routeNameByScenario = @{
        Oversharing = 'GetPurviewForAIOversharingRecommendation'
        Compliance  = 'GetPurviewForAIComplianceRecommendation'
        DataLeak    = 'GetPurviewForAIDataLeakRecommendation'
    }

    if ($Scenario -eq 'All') {
        return [pscustomobject]@{
            StartTime    = $resolvedStartTime
            EndTime      = $resolvedEndTime
            Oversharing  = Invoke-PurviewRegisteredRoute -Name $routeNameByScenario.Oversharing -TenantId $TenantId -PlaceholderValues $placeholderValues
            Compliance   = Invoke-PurviewRegisteredRoute -Name $routeNameByScenario.Compliance -TenantId $TenantId -PlaceholderValues $placeholderValues
            DataLeak     = Invoke-PurviewRegisteredRoute -Name $routeNameByScenario.DataLeak -TenantId $TenantId -PlaceholderValues $placeholderValues
        }
    }

    return Invoke-PurviewRegisteredRoute -Name $routeNameByScenario[$Scenario] -TenantId $TenantId -PlaceholderValues $placeholderValues
}
