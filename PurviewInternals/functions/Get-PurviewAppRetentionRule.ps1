function Get-PurviewAppRetentionRule {
    <#
    .SYNOPSIS
    Lists app retention rules.

    .DESCRIPTION
    Runs Get-AppRetentionComplianceRule through the Purview Admin API. Filters match exact strings without regard to case.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape. Raw cannot be combined with filters.

    .EXAMPLE
    Get-PurviewAppRetentionRule -Identity 'Retain roster plans'

    Looks up the app retention rule by its identity.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [ValidateNotNullOrEmpty()]
        [string]$Policy,

        [string]$TenantId,

        [switch]$Raw
    )

    $read = @{
        CmdletName                 = 'Get-AppRetentionComplianceRule'
        RefererPath                = '/datalifecyclemanagement/microsoft365/retentionpolicies'
        ClientPage                 = 'datalifecyclemanagementretentionpolicies@mip'
        TenantId                   = $TenantId
        Raw                        = $Raw
        BoundParameters            = $PSBoundParameters
        ResourceIdentityProperties = 'RuleId'
        FilterProperties           = [ordered]@{
            Identity = 'Identity', 'Name', 'DisplayName', 'UnrestrictedName', 'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'Id', 'RuleId'
            Policy   = 'Policy', 'PolicyId', 'PolicyName', 'PolicyGuid'
        }
    }
    Invoke-PurviewComplianceAdminRead @read
}
