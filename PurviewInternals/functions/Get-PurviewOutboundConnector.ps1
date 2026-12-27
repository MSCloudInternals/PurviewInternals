function Get-PurviewOutboundConnector {
    <#
    .SYNOPSIS
    Gets outbound connectors from Purview.

    .EXAMPLE
    Get-PurviewOutboundConnector -Name 'Partner outbound'

    Returns matching outbound connectors for the supplied name.
    #>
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
    Invoke-PurviewComplianceAdminRead -CmdletName 'Get-OutboundConnector' -RefererPath '/mailflow/connectors' -ClientPage 'Connectors' `
        -TenantId $TenantId -Raw:$Raw -BoundParameters $PSBoundParameters -FilterProperties $filters -ScalarFilters -ValidateRecordCollection -RequireValueArray -ValidateRecordIdentity -IdentityIsDisplayName -ExcludeServiceTypeHeader
}
