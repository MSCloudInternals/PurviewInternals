function Get-PurviewDlpSensitiveInformationTypeRulePackage {
    <#
    .SYNOPSIS
    Lists sensitive information type rule packages.

    .DESCRIPTION
    Runs Get-DlpSensitiveInformationTypeRulePackage through the Purview Admin API. Filters match exact strings without regard to case.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape. Raw cannot be combined with filters.

    .EXAMPLE
    Get-PurviewDlpSensitiveInformationTypeRulePackage -Identity 'Invoice classifiers'

    Looks up the DLP sensitive information type rule package by its identity.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [string]$Publisher,

        [string]$TenantId,

        [switch]$Raw
    )

    $read = @{
        CmdletName      = 'Get-DlpSensitiveInformationTypeRulePackage'
        RefererPath     = '/dataclassification/sensitiveinfotypes'
        ClientPage      = 'sensitiveinfotypes@mip'
        TenantId        = $TenantId
        Raw             = $Raw
        BoundParameters = $PSBoundParameters
        ResourceIdentityProperties = @('RulePackageId')
        ValidateRecordCollection = $true
        ValidateRecordIdentity = $true
        SkipNullRecord = $true
        AllowScalarResultData = $true
        AllowNestedResultData = $true
        FilterProperties = [ordered]@{
            Identity  = 'Identity', 'Name', 'DisplayName', 'UnrestrictedName', 'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'Id', 'RulePackageId', 'RuleCollectionName'
            Publisher = 'Publisher'
        }
    }
    Invoke-PurviewComplianceAdminRead @read
}
