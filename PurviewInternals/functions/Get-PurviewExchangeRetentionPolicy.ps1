function Get-PurviewExchangeRetentionPolicy {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$TenantId
    )

    $response = Invoke-PurviewAdminApiCommand -CmdletName 'Get-RetentionPolicy' -RefererPath '/datalifecyclemanagement/exchange/retentionpolicies' -ClientPage 'datalifecyclemanagementexchangeretentionpolicies@datagovernance' -TenantId $TenantId
    $policies = @(${response}?.value | Where-Object { $null -ne $_ })

    if ([string]::IsNullOrWhiteSpace($Name)) {
        return $policies
    }

    return @($policies | Where-Object { $_.Name -like $Name -or $_.Identity -like $Name })
}
