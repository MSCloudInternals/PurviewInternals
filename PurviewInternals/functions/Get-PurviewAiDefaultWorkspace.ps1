function Get-PurviewAiDefaultWorkspace {
    <#
    .SYNOPSIS
    Gets AI default workspaces from Purview.

    .EXAMPLE
    Get-PurviewAiDefaultWorkspace

    Returns the current AI default workspace for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    Invoke-PurviewRegisteredRoute -Name 'GetAiDefaultWorkspace' -TenantId $TenantId
}
