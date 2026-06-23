function Get-PurviewDlpSensitiveInformationType {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetDlpSensitiveInformationType' -TenantId $TenantId
}
