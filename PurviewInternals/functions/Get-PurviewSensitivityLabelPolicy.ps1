function Get-PurviewSensitivityLabelPolicy {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetSensitivityLabelPolicy' -TenantId $TenantId
}
