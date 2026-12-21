function Get-PurviewAIBaselineSummary {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetAIBaselineSummary' -TenantId $TenantId
}
