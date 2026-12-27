function Get-PurviewExchangeRetentionTag {
    <#
    .SYNOPSIS
    Gets Exchange retention tags from Purview.

    .EXAMPLE
    Get-PurviewExchangeRetentionTag -Name 'Finance archive'

    Returns matching Exchange retention tags for the supplied name.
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
        CmdletName        = 'Get-RetentionPolicyTag'
        RefererPath       = '/datalifecyclemanagement/exchange/retentiontags'
        ClientPage        = 'datalifecyclemanagementexchangeretentiontags@datagovernance'
        TenantId          = $TenantId
        PreserveJsonArray = $true
        UseExchangeAdmin  = $true
    }
    $response = Invoke-PurviewAdminApiCommand @request
    if (Test-PurviewComplianceAdminError -Response $response) {
        throw 'Purview reported that Get-RetentionPolicyTag failed.'
    }

    # Validate the whole response before downstream pipeline commands can act.
    $tags = @(Get-PurviewComplianceAdminRecord -Response $response -ResourceIdProperty 'ExchangeObjectId' -RequireRecordIdentity)
    if ($Raw) {
        if ($response -is [array]) {
            return ,$response
        }
        return $response
    }

    if ([string]::IsNullOrWhiteSpace($Name)) {
        return $tags
    }

    return @($tags | Where-Object { $_.Name -like $Name -or $_.Identity -like $Name })
}
