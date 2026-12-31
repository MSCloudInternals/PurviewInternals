function Get-PurviewComplianceManagerAssessment {
    <#
    .SYNOPSIS
    Gets Compliance Manager assessments from Purview.

    .PARAMETER PageSize
    Requests a page size from the service. The response can contain more rows.
    Local filters apply to the entire response.

    .EXAMPLE
    Get-PurviewComplianceManagerAssessment -Name 'Annual controls review'

    Returns matching Compliance Manager assessments for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$Name,

        [string]$RegulationName,

        [string]$GroupName,

        [ValidateRange(1, 500)]
        [int]$PageSize = 100,

        [string]$TenantId,

        [switch]$Raw
    )

    $filters = @('Name', 'RegulationName', 'GroupName').Where({ $PSBoundParameters.ContainsKey($_) })
    if ($Raw -and $filters.Count) {
        throw '-Raw cannot be combined with -Name or -RegulationName or -GroupName.'
    }

    $response = Invoke-PurviewProxyRequest -Method POST -Path '/apiproxy/cpm/v1.0/Assessments/List' -Body @{ pageSize = $PageSize } -TenantId $TenantId -PreserveJsonArray -ValidateJsonMemberNames -PreserveJsonDateStrings
    $recordProperties = @('Name', 'GroupName', 'GroupId', 'ProductId', 'ProductName', 'RegulationId', 'RegulationName', 'TemplateId')
    $records = @(Resolve-PurviewRecordCollection -Response $response -RecordProperties $recordProperties -PreserveJsonDateStrings)
    if ($Raw) {
        return ,$response
    }

    :recordLoop foreach ($record in $records) {
        foreach ($filter in $filters) {
            $value = $record.$filter
            if ($value -isnot [string] -or -not [string]::Equals($value, $PSBoundParameters[$filter], [StringComparison]::OrdinalIgnoreCase)) {
                continue recordLoop
            }
        }
        $record
    }
}
