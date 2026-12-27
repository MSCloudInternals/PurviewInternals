function Get-PurviewSupervisoryReviewRule {
    <#
    .SYNOPSIS
    Lists supervisory review rules.

    .DESCRIPTION
    Runs Get-SupervisoryReviewRule through the Purview Admin API. Filters match exact strings without regard to case.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape. Raw cannot be combined with filters.

    .EXAMPLE
    Get-PurviewSupervisoryReviewRule -Identity 'Sample trades'

    Looks up the supervisory review rule by its identity.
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
        CmdletName                 = 'Get-SupervisoryReviewRule'
        RefererPath                = '/settings/application-settings/cc'
        ClientPage                 = 'settings_appview@scc-runtime'
        TenantId                   = $TenantId
        Raw                        = $Raw
        BoundParameters            = $PSBoundParameters
        ResourceIdentityProperties = 'RuleId'
        ValidateRuleOwnership      = $true
        FilterProperties           = [ordered]@{
            Identity = 'Identity', 'Name', 'DisplayName', 'UnrestrictedName', 'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'Id', 'RuleId'
            Policy   = 'Policy', 'PolicyId', 'PolicyName', 'PolicyGuid'
        }
    }
    Invoke-PurviewComplianceAdminRead @read
}
