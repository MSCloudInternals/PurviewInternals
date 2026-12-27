function Get-PurviewHoldCompliancePolicy {
    <#
    .SYNOPSIS
    Lists hold compliance policies.

    .DESCRIPTION
    Runs Get-HoldCompliancePolicy through the Purview Admin API. Filters match exact strings without regard to case.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape. Raw cannot be combined with filters.

    .EXAMPLE
    Get-PurviewHoldCompliancePolicy -Identity 'Invoice hold'

    Looks up the hold Compliance policy by its identity.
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
        CmdletName                 = 'Get-HoldCompliancePolicy'
        RefererPath                = '/ediscovery'
        ClientPage                 = 'ediscovery@scc'
        TenantId                   = $TenantId
        Raw                        = $Raw
        BoundParameters            = $PSBoundParameters
        ResourceIdentityProperties = 'PolicyId'
        FilterProperties           = [ordered]@{
            Identity = 'Identity', 'Name', 'DisplayName', 'UnrestrictedName', 'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'Id', 'PolicyId'
        }
    }
    Invoke-PurviewComplianceAdminRead @read
}
