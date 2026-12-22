function Get-PurviewAIHubActionStatus {
    [CmdletBinding()]
    [OutputType([object])]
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
