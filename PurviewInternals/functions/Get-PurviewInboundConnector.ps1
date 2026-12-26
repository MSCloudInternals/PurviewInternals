function Get-PurviewInboundConnector {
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
    Invoke-PurviewComplianceAdminRead -CmdletName 'Get-InboundConnector' -RefererPath '/mailflow/connectors' -ClientPage 'Connectors' `
        -TenantId $TenantId -Raw:$Raw -BoundParameters $PSBoundParameters -FilterProperties $filters -ScalarFilters -ValidateRecordCollection -RequireValueArray -ValidateRecordIdentity -IdentityIsDisplayName -ExcludeServiceTypeHeader
}
