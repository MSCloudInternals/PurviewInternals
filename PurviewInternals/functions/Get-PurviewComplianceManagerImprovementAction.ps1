function Get-PurviewComplianceManagerImprovementAction {
    <#
    .SYNOPSIS
    Gets Compliance Manager improvement actions from Purview.

    .EXAMPLE
    Get-PurviewComplianceManagerImprovementAction

    Returns the current Compliance Manager improvement action for the connected tenant.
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

        [switch]$Raw
    )

    $filters = @('Title', 'ServiceName', 'ActionStatus').Where({ $PSBoundParameters.ContainsKey($_) })
    if ($Raw -and $filters.Count) {
        throw '-Raw cannot be combined with -Title or -ServiceName or -ActionStatus.'
    }

    $response = Invoke-PurviewProxyRequest -Method POST -Path '/apiproxy/cpm/v1.0/ImprovementActions/List' -Body @{ pageSize = $PageSize } -TenantId $TenantId -PreserveJsonArray -ValidateJsonMemberNames -PreserveJsonDateStrings
    $recordProperties = @('Id', 'Title', 'ServiceId', 'ServiceName', 'Score', 'MaxScore', 'ActionStatus', 'AssignedTo')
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
