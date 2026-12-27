function Get-PurviewExchangeRetentionPolicy {
    <#
    .SYNOPSIS
    Gets Exchange retention policies from Purview.

    .EXAMPLE
    Get-PurviewExchangeRetentionPolicy -Name 'Mailbox archive'

    Returns matching Exchange retention policies for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$TenantId,

        [switch]$Raw
    )

    if ($Raw -and $PSBoundParameters.ContainsKey('Name')) {
        throw '-Raw cannot be combined with -Name.'
    }

    $request = @{
        CmdletName        = 'Get-RetentionPolicy'
        RefererPath       = '/datalifecyclemanagement/exchange/retentionpolicies'
        ClientPage        = 'datalifecyclemanagementexchangeretentionpolicies@datagovernance'
        TenantId          = $TenantId
        PreserveJsonArray = $true
        UseExchangeAdmin  = $true
    }
    $response = Invoke-PurviewAdminApiCommand @request
    if (Test-PurviewComplianceAdminError -Response $response) {
        throw 'Purview reported that Get-RetentionPolicy failed.'
    }

    # Validate the whole response before downstream pipeline commands can act.
    $policies = @(Get-PurviewComplianceAdminRecord -Response $response -ResourceIdProperty 'ExchangeObjectId' -RequireRecordIdentity)
    if ($Raw) {
        if ($response -is [array]) {
            return ,$response
        }
        return $response
    }

    if ([string]::IsNullOrWhiteSpace($Name)) {
        return $policies
    }

    return @($policies | Where-Object { $_.Name -like $Name -or $_.Identity -like $Name })
}
