function Get-PurviewComplianceSearchAction {
    <#
    .SYNOPSIS
    Lists compliance search actions.

    .DESCRIPTION
    Runs Get-ComplianceSearchAction through the Purview Admin API. Filters match exact strings without regard to case.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape. Raw cannot be combined with filters.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [ValidateNotNullOrEmpty()]
        [string]$SearchName,

        [ValidateNotNullOrEmpty()]
        [string]$Action,

        [string]$TenantId,

        [switch]$Raw
    )

    if ($Raw -and ($PSBoundParameters.ContainsKey('Identity') -or $PSBoundParameters.ContainsKey('SearchName') -or $PSBoundParameters.ContainsKey('Action'))) {
        throw '-Raw cannot be combined with -Identity or -SearchName or -Action.'
    }

    $request = @{
        CmdletName        = 'Get-ComplianceSearchAction'
        RefererPath       = '/ediscovery'
        ClientPage        = 'ediscovery@scc'
        TenantId          = $TenantId
        PreserveJsonArray = $true
        AdditionalHeaders = @{
            'x-clientpkgversion' = '1.1.722.14'
            'x-servicetype'      = 'Ucc'
        }
    }
    $response = Invoke-PurviewAdminApiCommand @request
    if (Test-PurviewComplianceAdminError -Response $response) {
        throw 'Purview reported that Get-ComplianceSearchAction failed.'
    }
    if ($Raw) {
        if ($response -is [array]) {
            return ,$response
        }
        return $response
    }

    Get-PurviewComplianceAdminRecord -Response $response -ResourceIdProperty 'ActionId' | Where-Object {
        (-not $PSBoundParameters.ContainsKey('Identity') -or (Test-PurviewComplianceIdentifierMatch -StrictString -Target $Identity -Values @(
            $_.Identity, $_.Name, $_.DisplayName, $_.UnrestrictedName, $_.Guid, $_.ImmutableId, $_.ImmutableIdentity, $_.ExchangeObjectId, $_.Id, $_.ActionId
        ))) -and
        (-not $PSBoundParameters.ContainsKey('SearchName') -or (Test-PurviewComplianceIdentifierMatch -StrictString -Target $SearchName -Values @(
            $_.SearchName
        ))) -and
        (-not $PSBoundParameters.ContainsKey('Action') -or (Test-PurviewComplianceIdentifierMatch -StrictString -Target $Action -Values @(
            $_.Action, $_.ActionType
        )))
    }
}
