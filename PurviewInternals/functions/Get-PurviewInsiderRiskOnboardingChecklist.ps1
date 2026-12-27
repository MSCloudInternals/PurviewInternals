function Get-PurviewInsiderRiskOnboardingChecklist {
    <#
    .SYNOPSIS
    Gets Insider Risk onboarding checklist from Purview.

    .EXAMPLE
    Get-PurviewInsiderRiskOnboardingChecklist

    Shows completed and outstanding Insider Risk setup tasks.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetInsiderRiskOnboardingChecklist' -TenantId $TenantId
    if (Test-PurviewComplianceAdminError -Response $response) {
        throw 'Purview reported an error for GetInsiderRiskOnboardingChecklist.'
    }
    return $response
}
