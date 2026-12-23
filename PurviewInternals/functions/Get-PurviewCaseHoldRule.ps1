function Get-PurviewCaseHoldRule {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$Identity,

        [string]$Name,

        [string]$Policy,

        [string]$TenantId,

        [switch]$Raw
    )

    $filters = [ordered]@{
        Identity = @('Identity', 'Name', 'DisplayName', 'Guid', 'RuleId', 'ImmutableId', 'Id')
        Name = @('Name')
        Policy = @('Policy', 'PolicyName', 'PolicyId', 'PolicyGuid')
    }
    Invoke-PurviewComplianceAdminRead -CmdletName 'Get-CaseHoldRule' -RefererPath '/ediscovery' -ClientPage 'eDiscovery' `
        -TenantId $TenantId -Raw:$Raw -BoundParameters $PSBoundParameters -FilterProperties $filters -ValidateRecordCollection `
        -ResourceIdentityProperties @('RuleId') -ValidateRuleOwnership -RequireRecordIdentity -ScalarFilters
}
