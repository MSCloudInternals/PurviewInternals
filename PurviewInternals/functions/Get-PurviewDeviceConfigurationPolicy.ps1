function Get-PurviewDeviceConfigurationPolicy {
    <#
    .SYNOPSIS
    Gets device configuration policies from Purview.

    .EXAMPLE
    Get-PurviewDeviceConfigurationPolicy -Name 'Managed laptops'

    Returns matching device configuration policies for the supplied name.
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
    Invoke-PurviewComplianceAdminRead -CmdletName 'Get-DeviceConfigurationPolicy' -RefererPath '/informationprotection' -ClientPage 'InformationProtection' `
        -TenantId $TenantId -Raw:$Raw -BoundParameters $PSBoundParameters -FilterProperties $filters -ValidateRecordCollection -ValidateRecordIdentity -ScalarFilters
}
