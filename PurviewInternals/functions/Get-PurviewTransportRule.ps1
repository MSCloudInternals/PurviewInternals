function Get-PurviewTransportRule {
    <#
    .SYNOPSIS
    Gets transport rules from Purview.

    .EXAMPLE
    Get-PurviewTransportRule -Name 'Invoice review'

    Returns matching transport rules for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$Identity,

        [string]$Name,

        [string]$State,

        [string]$Mode,

        [string]$TenantId,

        [switch]$Raw
    )

    $filters = [ordered]@{
        Identity = @('Identity', 'Name', 'DisplayName', 'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'Id', 'RuleId')
        Name = @('Name')
        State = @('State')
        Mode = @('Mode')
    }
    Invoke-PurviewComplianceAdminRead -CmdletName 'Get-TransportRule' -RefererPath '/mailflow/rules' -ClientPage 'MailFlowRules' `
        -TenantId $TenantId -Raw:$Raw -BoundParameters $PSBoundParameters -FilterProperties $filters -ScalarFilters -ResourceIdentityProperties @('RuleId') -ValidateRecordCollection -RequireValueArray -ValidateRecordIdentity -ExcludeServiceTypeHeader
}
