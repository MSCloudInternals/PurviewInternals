function Get-PurviewGetStartedTask {
    <#
    .SYNOPSIS
    Lists onboarding tasks from Purview.

    .EXAMPLE
    Get-PurviewGetStartedTask | Select-Object -First 5

    Lists up to five onboarding tasks suggested by the portal.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetStartedTasks' -TenantId $TenantId -PreserveJsonArray
    Resolve-PurviewProxyCollection -Response $response -Raw:$Raw
}
