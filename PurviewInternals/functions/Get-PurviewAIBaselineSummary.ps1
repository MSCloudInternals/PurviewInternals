function Get-PurviewAIBaselineSummary {
    [CmdletBinding()]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetAIBaselineSummary' -TenantId $TenantId
}
