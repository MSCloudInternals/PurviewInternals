function Get-PurviewOrganizationConfig {
    <#
    .SYNOPSIS
    Gets organization configuration from Purview.

    .EXAMPLE
    Get-PurviewOrganizationConfig | Select-Object AuditDisabled, MailTipsAllTipsEnabled

    Checks audit and MailTips settings before proposing a change.
    #>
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
