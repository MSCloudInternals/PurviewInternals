function Get-PurviewRemoteDomain {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$Identity,

        [string]$Name,

        [string]$DomainName,

        [string]$TenantId,

        [switch]$Raw
    )

    $filters = [ordered]@{
        Identity = @('Identity', 'Name', 'DisplayName', 'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'Id')
        Name = @('Name')
        DomainName = @('DomainName')
    }
    Invoke-PurviewComplianceAdminRead -CmdletName 'Get-RemoteDomain' -RefererPath '/mailflow/remotedomains' -ClientPage 'RemoteDomains' `
        -TenantId $TenantId -Raw:$Raw -BoundParameters $PSBoundParameters -FilterProperties $filters -ScalarFilters -ValidateRecordCollection -RequireValueArray -ValidateRecordIdentity -IdentityIsDisplayName -ExcludeServiceTypeHeader
}
