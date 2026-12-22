function Get-PurviewDlpSensitiveInformationTypeRulePackage {
    <#
    .SYNOPSIS
    Lists sensitive information type rule packages.

    .DESCRIPTION
    Runs Get-DlpSensitiveInformationTypeRulePackage through the Purview Admin API. Filters match exact strings without regard to case.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape. Raw cannot be combined with filters.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [string]$Publisher,

        [string]$TenantId,

        [switch]$Raw
    )

    if ($Raw -and ($PSBoundParameters.ContainsKey('Identity') -or $PSBoundParameters.ContainsKey('Publisher'))) {
        throw '-Raw cannot be combined with -Identity or -Publisher.'
    }

    $request = @{
        CmdletName        = 'Get-DlpSensitiveInformationTypeRulePackage'
        RefererPath       = '/dataclassification/sensitiveinfotypes'
        ClientPage        = 'sensitiveinfotypes@mip'
        TenantId          = $TenantId
        PreserveJsonArray = $true
        AdditionalHeaders = @{
            'x-clientpkgversion' = '1.1.722.14'
            'x-servicetype'      = 'Ucc'
        }
    }
    $response = Invoke-PurviewAdminApiCommand @request
    if (Test-PurviewComplianceAdminError -Response $response) {
        throw 'Purview reported that Get-DlpSensitiveInformationTypeRulePackage failed.'
    }
    if ($Raw) {
        if ($response -is [array]) {
            return ,$response
        }
        return $response
    }

    Get-PurviewComplianceAdminRecord -Response $response | Where-Object {
        (-not $PSBoundParameters.ContainsKey('Identity') -or (Test-PurviewComplianceIdentifierMatch -StrictString -Target $Identity -Values @(
            $_.Identity, $_.Name, $_.DisplayName, $_.UnrestrictedName, $_.Guid, $_.ImmutableId, $_.ExchangeObjectId, $_.Id, $_.RulePackageId
        ))) -and
        (-not $PSBoundParameters.ContainsKey('Publisher') -or (Test-PurviewComplianceIdentifierMatch -StrictString -Target $Publisher -Values @(
            $_.Publisher
        )))
    }
}
