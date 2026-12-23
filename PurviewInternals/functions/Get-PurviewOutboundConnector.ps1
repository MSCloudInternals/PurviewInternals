function Get-PurviewOutboundConnector {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$Identity,

        [string]$Name,

        [string]$TenantId,

        [switch]$Raw
    )

    $filters = [ordered]@{
        Identity = @('Identity', 'Name', 'DisplayName', 'Guid', 'ImmutableId', 'Id')
        Name = @('Name')
    }
    Invoke-PurviewComplianceAdminRead -CmdletName 'Get-OutboundConnector' -RefererPath '/mailflow/connectors' -ClientPage 'Connectors' `
        -TenantId $TenantId -Raw:$Raw -BoundParameters $PSBoundParameters -FilterProperties $filters -ScalarFilters -ValidateRecordCollection -ExcludeServiceTypeHeader
}
