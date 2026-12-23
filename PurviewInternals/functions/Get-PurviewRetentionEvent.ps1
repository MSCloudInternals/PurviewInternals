function Get-PurviewRetentionEvent {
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
