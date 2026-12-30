function Get-PurviewComplianceSearchAction {
    <#
    .SYNOPSIS
    Lists compliance search actions.

    .DESCRIPTION
    Runs Get-ComplianceSearchAction through the Purview Admin API. Filters match exact strings without regard to case.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape. Raw cannot be combined with filters.

    .EXAMPLE
    Get-PurviewComplianceSearchAction -SearchName 'Invoice review'

    Lists actions associated with one search.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [ValidateNotNullOrEmpty()]
        [string]$SearchName,

        [ValidateNotNullOrEmpty()]
        [string]$Action,

        [string]$TenantId,

        [switch]$Raw
    )

    $read = @{
        CmdletName                 = 'Get-ComplianceSearchAction'
        RefererPath                = '/ediscovery'
        ClientPage                 = 'ediscovery@scc'
        TenantId                   = $TenantId
        Raw                        = $Raw
        BoundParameters            = $PSBoundParameters
        PreserveJsonNames          = $true
        ResourceIdentityProperties = 'ActionId'
        FilterProperties           = [ordered]@{
            Identity   = 'Identity', 'Name', 'DisplayName', 'UnrestrictedName', 'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'Id', 'ActionId'
            SearchName = 'SearchName'
            Action     = 'Action', 'ActionType'
        }
    }
    Invoke-PurviewComplianceAdminRead @read
}
