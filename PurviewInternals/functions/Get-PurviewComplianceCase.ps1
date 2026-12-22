function Get-PurviewComplianceCase {
    <#
    .SYNOPSIS
    Lists compliance cases.

    .DESCRIPTION
    Runs Get-ComplianceCase through the Purview Admin API. Filters match exact strings without regard to case.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape. Raw cannot be combined with filters.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [string]$Status,

        [string]$TenantId,

        [switch]$Raw
    )

    if ($Raw -and ($PSBoundParameters.ContainsKey('Identity') -or $PSBoundParameters.ContainsKey('Status'))) {
        throw '-Raw cannot be combined with -Identity or -Status.'
    }

    $request = @{
        CmdletName        = 'Get-ComplianceCase'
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
        throw 'Purview reported that Get-ComplianceCase failed.'
    }
    if ($Raw) {
        if ($response -is [array]) {
            return ,$response
        }
        return $response
    }

    Get-PurviewComplianceAdminRecord -Response $response -ResourceIdProperty 'CaseId' | Where-Object {
        (-not $PSBoundParameters.ContainsKey('Identity') -or (Test-PurviewComplianceIdentifierMatch -StrictString -Target $Identity -Values @(
            $_.Identity, $_.Name, $_.DisplayName, $_.UnrestrictedName, $_.Guid, $_.ImmutableId, $_.ImmutableIdentity, $_.ExchangeObjectId, $_.Id, $_.CaseId
        ))) -and
        (-not $PSBoundParameters.ContainsKey('Status') -or (Test-PurviewComplianceIdentifierMatch -StrictString -Target $Status -Values @(
            $_.Status
        )))
    }
}
