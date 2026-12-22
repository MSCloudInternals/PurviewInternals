function Get-PurviewComplianceSearch {
    <#
    .SYNOPSIS
    Lists compliance searches.

    .DESCRIPTION
    Runs Get-ComplianceSearch through the Purview Admin API. Filters match exact strings without regard to case.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape. Raw cannot be combined with filters.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [string]$Case,

        [string]$TenantId,

        [switch]$Raw
    )

    if ($Raw -and ($PSBoundParameters.ContainsKey('Identity') -or $PSBoundParameters.ContainsKey('Case'))) {
        throw '-Raw cannot be combined with -Identity or -Case.'
    }

    $request = @{
        CmdletName        = 'Get-ComplianceSearch'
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
        throw 'Purview reported that Get-ComplianceSearch failed.'
    }
    if ($Raw) {
        if ($response -is [array]) {
            return ,$response
        }
        return $response
    }

    Get-PurviewComplianceAdminRecord -Response $response | Where-Object {
        (-not $PSBoundParameters.ContainsKey('Identity') -or (Test-PurviewComplianceIdentifierMatch -StrictString -Target $Identity -Values @(
            $_.Identity, $_.Name, $_.DisplayName, $_.UnrestrictedName, $_.Guid, $_.ImmutableId, $_.ExchangeObjectId, $_.Id, $_.SearchId
        ))) -and
        (-not $PSBoundParameters.ContainsKey('Case') -or (Test-PurviewComplianceIdentifierMatch -StrictString -Target $Case -Values @(
            $_.Case, $_.CaseId, $_.CaseName
        )))
    }
}
