function Get-PurviewSupervisoryReviewPolicy {
    <#
    .SYNOPSIS
    Lists supervisory review policies.

    .DESCRIPTION
    Runs Get-SupervisoryReviewPolicyV2 through the Purview Admin API. Filters match exact strings without regard to case.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape. Raw cannot be combined with filters.

    .EXAMPLE
    Get-PurviewSupervisoryReviewPolicy -Identity 'Trade review'

    Looks up the supervisory review policy by its identity.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [string]$TenantId,

        [switch]$Raw
    )

    $read = @{
        CmdletName                 = 'Get-SupervisoryReviewPolicyV2'
        RefererPath                = '/settings/application-settings/cc'
        ClientPage                 = 'settings_appview@scc-runtime'
        TenantId                   = $TenantId
        Raw                        = $Raw
        BoundParameters            = $PSBoundParameters
        ResourceIdentityProperties = 'PolicyId', 'PolicyGuid'
        FilterProperties           = [ordered]@{
            Identity = 'Identity', 'Name', 'DisplayName', 'UnrestrictedName', 'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'Id', 'PolicyId', 'PolicyGuid'
        }
    }
    Invoke-PurviewComplianceAdminRead @read
}
