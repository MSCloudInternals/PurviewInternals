function Get-PurviewComplianceManagerOverview {
    <#
    .SYNOPSIS
    Gets Compliance Manager overview from Purview.

    .EXAMPLE
    Get-PurviewComplianceManagerOverview

    Returns the current Compliance Manager overview for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    $applicationUserContext = Invoke-PurviewRegisteredRoute -Name 'GetComplianceManagerApplicationUserContext' -TenantId $TenantId
    $postureSummary = Invoke-PurviewRegisteredRoute -Name 'GetComplianceManagerPostureSummary' -TenantId $TenantId

    return [pscustomobject]@{
        UserInfo                                 = $applicationUserContext.userInfo
        TenantInfo                               = $applicationUserContext.tenantInfo
        Flights                                  = @($applicationUserContext.flights)
        ScopedAuthorizationRights                = $applicationUserContext.scopedAuthorizationRights
        HasComplianceManagerAdministrationRights = $applicationUserContext.hasComplianceManagerAdministrationRights
        OverallScore                             = $postureSummary.overallScore
        ServiceSummary                           = @($postureSummary.serviceSummary)
        RegulationSummary                        = @($postureSummary.regulationSummary)
        ActionTypeSummary                        = $postureSummary.aggregatedScorePerActionTypeMap
        ApplicationUserContext                   = $applicationUserContext
        PostureSummary                           = $postureSummary
    }
}
