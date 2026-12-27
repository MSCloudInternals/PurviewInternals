function Get-PurviewRetentionEvent {
    <#
    .SYNOPSIS
    Gets retention events from Purview.

    .EXAMPLE
    Get-PurviewRetentionEvent | Select-Object -First 5

    Shows up to five retention events visible to the current account.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetRetentionEvent' -TenantId $TenantId -PreserveJsonArray
    $resourceIds = 'EventId', 'RetentionEventId'
    $recordFields = @(Get-PurviewComplianceStableIdentityField -ResourceIdProperty $resourceIds) + @(Get-PurviewComplianceRecordDisplayField)
    $records = @(Resolve-PurviewRecordCollection -Response $response -RecordProperties $recordFields `
            -AdditionalEnvelopeIdentityProperties (Get-PurviewComplianceRecordOwnershipField) -SkipNullRecord)
    if ($records.Count) {
        $null = Resolve-PurviewCompliancePipelineIdentity -InputObject $records -ResourceIdProperty $resourceIds -PreferAssignedGuid -ValidateRecordIdentity
    }
    if ($Raw) {
        return ,$response
    }
    $records
}
