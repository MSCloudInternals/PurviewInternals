function Get-PurviewSupervisoryReviewRule {
    <#
    .SYNOPSIS
    Lists supervisory review rules.

    .DESCRIPTION
    Runs Get-SupervisoryReviewRule through the Purview Admin API. Filters match exact strings without regard to case.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape. Raw cannot be combined with filters.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [ValidateNotNullOrEmpty()]
        [string]$Policy,

        [string]$TenantId,

        [switch]$Raw
    )

    if ($Raw -and ($PSBoundParameters.ContainsKey('Identity') -or $PSBoundParameters.ContainsKey('Policy'))) {
        throw '-Raw cannot be combined with -Identity or -Policy.'
    }

    $request = @{
        CmdletName        = 'Get-SupervisoryReviewRule'
        RefererPath       = '/settings/application-settings/cc'
        ClientPage        = 'settings_appview@scc-runtime'
        TenantId          = $TenantId
        PreserveJsonArray = $true
        AdditionalHeaders = @{
            'x-clientpkgversion' = '1.1.722.14'
            'x-servicetype'      = 'Ucc'
        }
    }
    $response = Invoke-PurviewAdminApiCommand @request
    if (Test-PurviewComplianceAdminError -Response $response) {
        throw 'Purview reported that Get-SupervisoryReviewRule failed.'
    }
    if ($Raw) {
        if ($response -is [array]) {
            return ,$response
        }
        return $response
    }

    $records = @(Get-PurviewComplianceAdminRecord -Response $response -ResourceIdProperty 'RuleId')
    foreach ($record in $records) {
        if (-not (Test-PurviewComplianceRulePolicy -Rule $record)) {
            throw 'Conflicting compliance rule policy ownership.'
        }
    }
    $records | Where-Object {
        (-not $PSBoundParameters.ContainsKey('Identity') -or (Test-PurviewComplianceIdentifierMatch -StrictString -Target $Identity -Values @(
            $_.Identity, $_.Name, $_.DisplayName, $_.UnrestrictedName, $_.Guid, $_.ImmutableId, $_.ImmutableIdentity, $_.ExchangeObjectId, $_.Id, $_.RuleId
        ))) -and
        (-not $PSBoundParameters.ContainsKey('Policy') -or (Test-PurviewComplianceIdentifierMatch -StrictString -Target $Policy -Values @(
            $_.Policy, $_.PolicyId, $_.PolicyName, $_.PolicyGuid
        )))
    }
}
