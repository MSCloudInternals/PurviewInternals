function Get-PurviewComplianceCase {
    <#
    .SYNOPSIS
    Lists compliance cases.

    .DESCRIPTION
    Runs Get-ComplianceCase through the Purview Admin API. Identity and Status match exact strings locally without regard to case.

    .PARAMETER ForRoleGroup
    Ask Purview for Standard cases associated with one role group by name.
    The result does not establish individual access. Cannot be combined with Raw.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape. Raw cannot be combined with filters.

    .EXAMPLE
    Get-PurviewComplianceCase -Identity 'Invoice dispute'

    Looks up the Compliance case by its identity.

    .EXAMPLE
    Get-PurviewComplianceCase -ForRoleGroup 'Case Review' -Status Active

    Lists active cases returned for the Case Review group.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [string]$Status,

        [string]$TenantId,

        [switch]$Raw,

        [ValidateNotNullOrWhiteSpace()]
        [string]$ForRoleGroup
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
    if ($PSBoundParameters.ContainsKey('ForRoleGroup')) {
        if ($Raw) { throw '-Raw cannot be combined with -ForRoleGroup.' }
        if ($TenantId -and $TenantId -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9.-]*\z') { throw 'Invalid tenant ID.' }
        $read.ScopedParameters = @{ RoleGroup = $ForRoleGroup }
        $read.ValidateRecordIdentity = $true
        $read.ScalarFilters = $true
    }
    Invoke-PurviewComplianceAdminRead @read
}
