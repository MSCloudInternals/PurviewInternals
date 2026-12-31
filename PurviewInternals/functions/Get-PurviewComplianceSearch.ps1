function Get-PurviewComplianceSearch {
    <#
    .SYNOPSIS
    Lists compliance searches.

    .DESCRIPTION
    Runs Get-ComplianceSearch through the Purview Admin API. Filters match exact strings without regard to case.

    .PARAMETER Case
    Filters the unscoped inventory locally by case, case ID or case name.

    .PARAMETER ForCase
    Requests searches for a Standard case by name from Purview. Identity
    still filters locally. Cannot be combined with Case or Raw.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape. Raw cannot be combined with filters.

    .EXAMPLE
    Get-PurviewComplianceSearch -Identity 'Invoice review'

    Looks up the Compliance search by its identity.
    .EXAMPLE
    Get-PurviewComplianceSearch -ForCase 'Investigation A'

    Requests searches associated with one Standard case.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [string]$Case,

        [string]$TenantId,

        [switch]$Raw,

        [ValidateNotNullOrWhiteSpace()]
        [string]$ForCase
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
    if ($PSBoundParameters.ContainsKey('ForCase')) {
        if ($Raw -or $PSBoundParameters.ContainsKey('Case')) { throw '-ForCase cannot be combined with -Case or -Raw.' }
        if ($TenantId -and $TenantId -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9.-]*\z') { throw 'Invalid tenant ID.' }
        $read.ScopedParameters = @{ Case = $ForCase }
        $read.ValidateRecordIdentity = $true
        $read.ScalarFilters = $true
    }
    Invoke-PurviewComplianceAdminRead @read
}
