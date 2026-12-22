function Get-PurviewAiDefaultWorkspace {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    Invoke-PurviewRegisteredRoute -Name 'GetAiDefaultWorkspace' -TenantId $TenantId
}
