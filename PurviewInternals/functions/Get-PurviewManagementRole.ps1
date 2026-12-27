function Get-PurviewManagementRole {
    <#
    .SYNOPSIS
    Lists management roles.

    .DESCRIPTION
    Runs Get-ManagementRole through the Purview Admin API. Filters match exact strings without regard to case.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape. Raw cannot be combined with filters.

    .EXAMPLE
    Get-PurviewManagementRole -Identity 'Recipient reviewers'

    Looks up the management role by its identity.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [ValidateNotNullOrEmpty()]
        [string]$RoleType,

        [string]$TenantId,

        [switch]$Raw
    )

    $read = @{
        CmdletName                 = 'Get-ManagementRole'
        RefererPath                = '/settings/purviewpermissions'
        ClientPage                 = 'purviewpermissions@permission'
        TenantId                   = $TenantId
        Raw                        = $Raw
        BoundParameters            = $PSBoundParameters
        ResourceIdentityProperties = 'RoleId'
        FilterProperties           = [ordered]@{
            Identity = 'Identity', 'Name', 'DisplayName', 'UnrestrictedName', 'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'Id', 'RoleId'
            RoleType = 'RoleType'
        }
    }
    Invoke-PurviewComplianceAdminRead @read -ValidateRecordCollection -ValidateRecordIdentity -RequireValueArray -ScalarFilters -ExcludeServiceTypeHeader
}
