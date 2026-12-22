function Get-PurviewInsiderRiskOnboardingChecklist {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    Invoke-PurviewRegisteredRoute -Name 'GetInsiderRiskOnboardingChecklist' -TenantId $TenantId
}
