function Get-PurviewCaseHoldRule {
    <#
    .SYNOPSIS
    Gets case hold rules from Purview.

    .EXAMPLE
    Get-PurviewCaseHoldRule -Name 'Invoice hold'

    Returns matching case hold rules for the supplied name.
    #>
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
        Identity = @('Identity', 'Name', 'DisplayName', 'Guid', 'RuleId', 'ImmutableId', 'ImmutableIdentity', 'Id')
        Name = @('Name')
        Policy = @('Policy', 'PolicyName', 'PolicyId', 'PolicyGuid')
    }
    Invoke-PurviewComplianceAdminRead -CmdletName 'Get-CaseHoldRule' -RefererPath '/ediscovery' -ClientPage 'eDiscovery' `
        -TenantId $TenantId -Raw:$Raw -BoundParameters $PSBoundParameters -FilterProperties $filters -ValidateRecordCollection `
        -ResourceIdentityProperties @('RuleId') -ValidateRuleIdentity -ScalarFilters
}
