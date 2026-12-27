function Get-PurviewAiDefaultWorkspace {
    <#
    .SYNOPSIS
    Gets AI default workspaces from Purview.

    .EXAMPLE
    Get-PurviewAiDefaultWorkspace

    Identifies the default workspace used by the AI experience.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    Invoke-PurviewRegisteredRoute -Name 'GetAiDefaultWorkspace' -TenantId $TenantId
}
