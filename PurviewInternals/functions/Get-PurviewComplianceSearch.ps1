function Get-PurviewComplianceSearch {
    <#
    .SYNOPSIS
    Lists compliance searches.

    .DESCRIPTION
    Runs Get-ComplianceSearch through the Purview Admin API. Filters match exact strings without regard to case.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape. Raw cannot be combined with filters.

    .EXAMPLE
    Get-PurviewComplianceSearch -Identity 'Invoice review'

    Looks up the Compliance search by its identity.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [string]$Case,

        [string]$TenantId,

        [switch]$Raw
    )

    $read = @{
        CmdletName      = 'Get-ComplianceSearch'
        RefererPath     = '/ediscovery'
        ClientPage      = 'ediscovery@scc'
        TenantId        = $TenantId
        Raw             = $Raw
        BoundParameters = $PSBoundParameters
        PreserveJsonNames          = $true
        ResourceIdentityProperties = @('SearchId')
        FilterProperties = [ordered]@{
            Identity = 'Identity', 'Name', 'DisplayName', 'UnrestrictedName', 'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'Id', 'SearchId'
            Case     = 'Case', 'CaseId', 'CaseName'
        }
    }
    Invoke-PurviewComplianceAdminRead @read
}
