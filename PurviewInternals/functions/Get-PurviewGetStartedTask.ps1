function Get-PurviewGetStartedTask {
    <#
    .SYNOPSIS
    Lists onboarding tasks from Purview.

    .EXAMPLE
    Get-PurviewGetStartedTask

    Returns the list of onboarding tasks for the connected tenant.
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
