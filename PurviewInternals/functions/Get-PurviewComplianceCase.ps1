function Get-PurviewComplianceCase {
    <#
    .SYNOPSIS
    Lists compliance cases.

    .DESCRIPTION
    Runs Get-ComplianceCase through the Purview Admin API. Filters match exact strings without regard to case.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape. Raw cannot be combined with filters.

    .EXAMPLE
    Get-PurviewComplianceCase -Identity 'Invoice dispute'

    Looks up the Compliance case by its identity.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [string]$Status,

        [string]$TenantId,

        [switch]$Raw
    )

    $read = @{
        CmdletName                 = 'Get-ComplianceCase'
        RefererPath                = '/ediscovery'
        ClientPage                 = 'ediscovery@scc'
        TenantId                   = $TenantId
        Raw                        = $Raw
        BoundParameters            = $PSBoundParameters
        PreserveJsonNames          = $true
        ResourceIdentityProperties = 'CaseId'
        FilterProperties           = [ordered]@{
            Identity = 'Identity', 'Name', 'DisplayName', 'UnrestrictedName', 'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'Id', 'CaseId'
            Status   = 'Status'
        }
    }
    Invoke-PurviewComplianceAdminRead @read
}
