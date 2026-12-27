function Get-PurviewAIBaselineSummary {
    <#
    .SYNOPSIS
    Gets AI baseline summary from Purview.

    .EXAMPLE
    Get-PurviewAIBaselineSummary

    Returns the current AI baseline summary for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetAIBaselineSummary' -TenantId $TenantId
}
