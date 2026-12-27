function Get-PurviewComplianceManagerRegulationTemplate {
    <#
    .SYNOPSIS
    Gets Compliance Manager regulation templates from Purview.

    .EXAMPLE
    Get-PurviewComplianceManagerRegulationTemplate -Name 'ISO 27001'

    Returns matching Compliance Manager regulation templates for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [string]$TenantId,

        [switch]$Raw
    )

    if ($Raw -and $PSBoundParameters.ContainsKey('Name')) {
        throw '-Raw cannot be combined with -Name.'
    }

    $response = Invoke-PurviewRegisteredRoute -Name 'GetComplianceManagerRegulationTemplates' -TenantId $TenantId -PreserveJsonArray
    if (-not $PSBoundParameters.ContainsKey('Name')) {
        Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetComplianceManagerRegulationTemplates'
        return
    }

    Resolve-PurviewDataInsightsResult -Response $response -ResourceName 'GetComplianceManagerRegulationTemplates' | Where-Object {
        ($null -ne $_.Name -and $_.Name -like $Name) -or
        ($null -ne $_.Title -and $_.Title -like $Name)
    }
}
