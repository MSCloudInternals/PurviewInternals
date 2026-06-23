function Get-PurviewAutoSensitivityLabelPolicy {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetAutoSensitivityLabelPolicy' -TenantId $TenantId
}
