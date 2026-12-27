function Get-PurviewEDiscoveryCaseAdmin {
    <#
    .SYNOPSIS
    Lists eDiscovery case administrators.

    .DESCRIPTION
    Runs Get-eDiscoveryCaseAdmin through the Purview Admin API. Filters match exact strings without regard to case.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape. Raw cannot be combined with filters.

    .EXAMPLE
    Get-PurviewEDiscoveryCaseAdmin -Identity 'reviewer@example.com'

    Looks up the eDiscovery case admin by its identity.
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
        CmdletName                 = 'Get-eDiscoveryCaseAdmin'
        RefererPath                = '/ediscovery'
        ClientPage                 = 'ediscovery@scc'
        TenantId                   = $TenantId
        Raw                        = $Raw
        BoundParameters            = $PSBoundParameters
        ResourceIdentityProperties = 'UserId', 'AdminId', 'User', 'UserPrincipalName', 'PrimarySmtpAddress'
        FilterProperties           = [ordered]@{
            Identity = 'Identity', 'Name', 'DisplayName', 'UnrestrictedName', 'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'Id', 'UserId', 'AdminId', 'User', 'UserPrincipalName', 'PrimarySmtpAddress'
        }
    }
    Invoke-PurviewComplianceAdminRead @read -ValidateRecordCollection -ValidateRecordIdentity -RequireValueArray -ScalarFilters
}
