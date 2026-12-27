function Get-PurviewDeviceTenantPolicy {
    <#
    .SYNOPSIS
    Gets device tenant policies from Purview.

    .EXAMPLE
    Get-PurviewDeviceTenantPolicy -Name 'Corporate devices'

    Returns matching device tenant policies for the supplied name.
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
    Invoke-PurviewComplianceAdminRead -CmdletName 'Get-DeviceTenantPolicy' -RefererPath '/informationprotection' -ClientPage 'InformationProtection' `
        -TenantId $TenantId -Raw:$Raw -BoundParameters $PSBoundParameters -FilterProperties $filters -ValidateRecordCollection -ValidateRecordIdentity -ScalarFilters
}
