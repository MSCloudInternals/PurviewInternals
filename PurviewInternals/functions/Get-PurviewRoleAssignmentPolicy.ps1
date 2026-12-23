function Get-PurviewRoleAssignmentPolicy {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$Identity,

        [string]$Name,

        [string]$TenantId,

        [switch]$Raw
    )

    $filters = [ordered]@{
        Identity = @('Identity', 'Name', 'DisplayName', 'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'Id')
        Name = @('Name')
    }
    Invoke-PurviewComplianceAdminRead -CmdletName 'Get-RoleAssignmentPolicy' -RefererPath '/permissions' -ClientPage 'Permissions' `
        -TenantId $TenantId -Raw:$Raw -BoundParameters $PSBoundParameters -FilterProperties $filters -ValidateRecordCollection `
        -ValidateRecordIdentity -ExcludeServiceTypeHeader
}
