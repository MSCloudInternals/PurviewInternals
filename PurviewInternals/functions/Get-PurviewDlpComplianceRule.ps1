function Get-PurviewDlpComplianceRule {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetDlpComplianceRule' -TenantId $TenantId
}
