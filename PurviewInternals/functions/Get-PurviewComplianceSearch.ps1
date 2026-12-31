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

    .PARAMETER JobRunId
    Returns only JobRunId, CaseId, Status and Items for one case search
    by its assigned job GUID. Use alone or with TenantId. An item count
    of zero does not establish that the job has finished.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape. Raw cannot be combined with filters.

    .EXAMPLE
    Get-PurviewComplianceSearch -Identity 'Invoice review'

    Looks up the Compliance search by its identity.

    .EXAMPLE
    Get-PurviewComplianceSearch -ForCase 'Investigation A'

    Requests searches associated with one Standard case.

    .EXAMPLE
    Get-PurviewComplianceSearch -JobRunId $search.JobRunId

    Checks the current state of one case search without returning query or location details.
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
        [string]$ForCase,

        [ValidateNotNullOrWhiteSpace()]
        [string]$JobRunId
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
    if ($PSBoundParameters.ContainsKey('JobRunId')) {
        $job = Get-PurviewComplianceAssignedGuid -Value $JobRunId
        if (-not $job -or $Raw -or $PSBoundParameters.ContainsKey('Identity') -or
            $PSBoundParameters.ContainsKey('Case') -or $PSBoundParameters.ContainsKey('ForCase')) {
            throw 'Specify one assigned job GUID without -Identity, -Case, -ForCase or -Raw.'
        }
        if ($PSBoundParameters.ContainsKey('TenantId') -and [string]::IsNullOrWhiteSpace($TenantId)) {
            throw 'Specify a nonblank tenant ID or omit -TenantId.'
        }
        $previousError = if ($global:Error.Count) { $global:Error[0] }
        try {
            $session = $script:purviewPortalSession
            $guard = Get-PurviewComplianceConnectionGuard -TrackActiveTenant
            $tenant = Resolve-PurviewSessionTenantId -WebSession $session -TenantId $TenantId
            if (-not $session -or $tenant -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9.-]*\z') { throw 'Invalid connection.' }
            $read.TenantId = $tenant
            $read.ScopedParameters = @{ Identity = $job }
            $read.ResourceIdentityProperties = 'SearchId', 'JobRunId', 'CaseId'
            Assert-PurviewConnectionNotDisconnected @guard
            # An unresolved server identity can return an unfiltered inventory.
            $rows = @(Invoke-PurviewComplianceAdminRead @read)
            if ($rows.Count -ne 1) { throw 'Expected one search.' }
            $row = $rows[0]
            $caseId = Get-PurviewComplianceAssignedGuid -Value $row.CaseId
            if (-not $caseId -or (Get-PurviewComplianceAssignedGuid -Value $row.JobRunId) -ne $job -or
                (Get-PurviewComplianceAssignedGuid -Value $row.Identity) -ne $job -or
                $row.Status -isnot [string] -or $row.Status -cnotmatch '\A[A-Za-z][A-Za-z0-9_]{0,63}\z' -or
                ($null -ne $row.Items -and (($row.Items -isnot [int] -and $row.Items -isnot [long]) -or $row.Items -lt 0))) {
                throw 'Invalid search job.'
            }
            Assert-PurviewConnectionNotDisconnected @guard -AfterDispatch
            if (-not [object]::ReferenceEquals($session, $script:purviewPortalSession)) { throw 'Session changed.' }
        }
        catch {
            Clear-PurviewAuthErrorHistory -Previous $previousError
            throw 'Unable to verify compliance search job status.'
        }
        return [pscustomobject][ordered]@{
            PSTypeName = 'PurviewPortal.ComplianceSearchJobStatus'
            JobRunId   = $job
            CaseId     = $caseId
            Status     = $row.Status
            Items      = $row.Items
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
