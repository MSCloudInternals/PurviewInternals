function Get-PurviewComplianceManagerImprovementAction {
    <#
    .SYNOPSIS
    Gets Compliance Manager improvement actions from Purview.

    .PARAMETER PageSize
    Requests a page size from the service. The response can contain more rows.
    Local filters apply to the entire response.

    .PARAMETER WorkListSize
    Returns one work list with up to 1,000 matching actions in response order.
    ResponseCount, MatchedCount and OmittedCount describe this response only.

    .PARAMETER ForAssessment
    Limit the work list to actions linked to this nonzero assessment GUID.
    Requires WorkListSize. The comparison runs locally against AssessmentDetails.

    .EXAMPLE
    Get-PurviewComplianceManagerImprovementAction -ActionStatus FailedHighRisk -WorkListSize 10

    Returns up to ten matching actions and counts any additional matches.

    .EXAMPLE
    Get-PurviewComplianceManagerImprovementAction -PageSize 25

    Requests a page size of 25 and returns all improvement actions in the response.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$Title,

        [string]$ServiceName,

        [string]$ActionStatus,

        [ValidateRange(1, 1000)]
        [int]$PageSize = 500,

        [string]$TenantId,

        [switch]$Raw,

        [ValidateRange(1, 1000)]
        [int]$WorkListSize,

        [guid]$ForAssessment
    )

    $filters = @('Title', 'ServiceName', 'ActionStatus').Where({ $PSBoundParameters.ContainsKey($_) })
    if ($Raw -and $filters.Count) {
        throw '-Raw cannot be combined with -Title or -ServiceName or -ActionStatus.'
    }

    $workList = $PSBoundParameters.ContainsKey('WorkListSize')
    $byAssessment = $PSBoundParameters.ContainsKey('ForAssessment')
    if ($byAssessment -and (-not $workList -or $ForAssessment -eq [guid]::Empty)) {
        throw '-ForAssessment requires a nonzero GUID and -WorkListSize.'
    }
    $options = @{}
    if ($workList) {
        if ($Raw) { throw '-Raw cannot be combined with -WorkListSize.' }
        $options.RequireHttp200 = $true
    }

    $response = Invoke-PurviewProxyRequest -Method POST -Path '/apiproxy/cpm/v1.0/ImprovementActions/List' -Body @{ pageSize = $PageSize } -TenantId $TenantId -PreserveJsonArray -ValidateJsonMemberNames -PreserveJsonDateStrings @options
    if ($workList -and $response -isnot [array]) {
        throw 'Expected an array of Compliance Manager improvement actions.'
    }
    $recordProperties = @('Id', 'Title', 'ServiceId', 'ServiceName', 'Score', 'MaxScore', 'ActionStatus', 'AssignedTo')
    $records = @(Resolve-PurviewRecordCollection -Response $response -RecordProperties $recordProperties -PreserveJsonDateStrings)
    if ($Raw) {
        return ,$response
    }

    if ($workList) {
        $ids = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $items = [Collections.Generic.List[object]]::new()
        $matchedCount = 0
    }

    :recordLoop foreach ($record in $records) {
        if ($workList) {
            $id = Get-PurviewComplianceAssignedGuid -Value $record.Id
            if (-not $id -or -not $ids.Add($id)) {
                throw 'Invalid or duplicate Compliance Manager action identifier.'
            }
            $owner = $null
            if ($null -ne $record.AssignedTo) {
                $assignment = [guid]::Empty
                if ($record.AssignedTo -isnot [string] -or $record.AssignedTo -match '\p{Cc}' -or
                    -not [guid]::TryParse($record.AssignedTo, [ref]$assignment)) {
                    throw 'Invalid Compliance Manager assignment identifier.'
                }
                if ($assignment -ne [guid]::Empty) { $owner = $assignment.ToString() }
            }
            foreach ($field in 'Title', 'ServiceName', 'ActionStatus') {
                if ($record.$field -isnot [string] -or [string]::IsNullOrWhiteSpace($record.$field)) {
                    throw 'Invalid Compliance Manager action field.'
                }
            }
        }
        if ($byAssessment) {
            $links = $record.AssessmentDetails
            $invalid = 'Invalid Compliance Manager assessment links.'
            if ($links -isnot [array]) { throw $invalid }
            $assessments = [Collections.Generic.HashSet[guid]]::new()
            foreach ($link in $links) {
                if ($link.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject]) { throw $invalid }
                $assessmentId = Get-PurviewComplianceAssignedGuid -Value $link.AssessmentId
                if (-not $assessmentId -or -not $assessments.Add($assessmentId)) { throw $invalid }
            }
            if (-not $assessments.Contains($ForAssessment)) { continue recordLoop }
        }
        foreach ($filter in $filters) {
            $value = $record.$filter
            if ($value -isnot [string] -or -not [string]::Equals($value, $PSBoundParameters[$filter], [StringComparison]::OrdinalIgnoreCase)) {
                continue recordLoop
            }
        }
        if (-not $workList) {
            $record
            continue
        }
        $matchedCount++
        if ($items.Count -lt $WorkListSize) {
            $items.Add([pscustomobject]@{
                Id = $id
                Title = $record.Title
                ServiceName = $record.ServiceName
                ActionStatus = $record.ActionStatus
                AssignedTo = $owner
            })
        }
    }

    if ($workList) {
        [pscustomobject]@{
            PSTypeName = 'PurviewPortal.ComplianceManagerActionWorkList'
            ResponseCount = $records.Count
            MatchedCount = $matchedCount
            OmittedCount = $matchedCount - $items.Count
            Records = $items.ToArray()
        }
    }
}
