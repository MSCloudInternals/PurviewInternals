function Get-PurviewManagementRoleAssignment {
    <#
    .SYNOPSIS
    Gets management role assignments from Purview.

    .EXAMPLE
    Get-PurviewManagementRoleAssignment -Name 'Invoice reviewers'

    Returns matching management role assignments for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$Identity,

        [string]$Name,

        [string]$Role,

        [ValidatePattern('^[^\p{Cc}]*\z')]
        [string]$RoleAssignee,

        [string]$TenantId,

        [switch]$Raw
    )

    $filters = [ordered]@{
        Identity = @('Identity', 'Name', 'DisplayName', 'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'Id')
        Name = @('Name')
        Role = @('Role')
        RoleAssignee = @('RoleAssignee', 'RoleAssigneeName')
    }
    Invoke-PurviewComplianceAdminRead -CmdletName 'Get-ManagementRoleAssignment' -RefererPath '/permissions' -ClientPage 'Permissions' `
        -TenantId $TenantId -Raw:$Raw -BoundParameters $PSBoundParameters -FilterProperties $filters -ValidateRecordCollection -ValidateRecordIdentity -RequireValueArray -ExcludeServiceTypeHeader -ScalarFilters
}
