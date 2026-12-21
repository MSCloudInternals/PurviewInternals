function Get-PurviewExchangeRetentionTag {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$TenantId
    )

    $response = Invoke-PurviewAdminApiCommand -CmdletName 'Get-RetentionPolicyTag' -RefererPath '/datalifecyclemanagement/exchange/retentiontags' -ClientPage 'datalifecyclemanagementexchangeretentiontags@datagovernance' -TenantId $TenantId
    $tags = @($response.value)

    if ([string]::IsNullOrWhiteSpace($Name)) {
        return $tags
    }

    return @($tags | Where-Object { $_.Name -like $Name -or $_.Identity -like $Name })
}
