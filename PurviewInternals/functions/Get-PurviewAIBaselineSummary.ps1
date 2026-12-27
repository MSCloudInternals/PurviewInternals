function Get-PurviewAIBaselineSummary {
    <#
    .SYNOPSIS
    Gets AI baseline summary from Purview.

    .EXAMPLE
    Get-PurviewAIBaselineSummary

    Shows the baseline used to assess AI-related activity.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetAIBaselineSummary' -TenantId $TenantId
}
