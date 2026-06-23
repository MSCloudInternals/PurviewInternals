function Get-PurviewSensitivityLabel {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetSensitivityLabel' -TenantId $TenantId
}
