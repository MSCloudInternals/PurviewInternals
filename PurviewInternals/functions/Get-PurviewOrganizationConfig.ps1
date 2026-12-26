function Get-PurviewOrganizationConfig {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    Invoke-PurviewComplianceAdminRead -CmdletName 'Get-OrganizationConfig' -RefererPath '/settings' -ClientPage 'Settings' `
        -TenantId $TenantId -Raw:$Raw -BoundParameters $PSBoundParameters `
        -RecordProperties (Get-PurviewOrganizationConfigField) -ValidateRecordCollection -RequireValueArray -SingletonConfig -ExcludeServiceTypeHeader
}
