function Get-PurviewAIHubActionStatus {
    <#
    .SYNOPSIS
    Gets AI hub action status from Purview.

    .EXAMPLE
    Get-PurviewAIHubActionStatus

    Returns the current AI hub action status for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([object], [object[]])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetAIHubActionStatus' -TenantId $TenantId -PreserveJsonArray

    if ($Raw) {
        return ,$response
    }

    $response | Where-Object { $null -ne $_ }
}
