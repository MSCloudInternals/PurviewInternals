function Get-PurviewRetentionPolicy {
    <#
    .SYNOPSIS
    Gets retention policies from Purview.

    .PARAMETER Raw
    Returns the original service response for inspection, including errors or ambiguous policy IDs.
    The default listing validates all targets before emitting the first policy.

    .EXAMPLE
    Get-PurviewRetentionPolicy | Select-Object Name, Enabled

    Lists policy names and enabled states. A failed response stops the command before any policies reach the pipeline.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetRetentionPolicy' -TenantId $TenantId -PreserveJsonArray
    if ($Raw) { return ,$response }
    $records = @(Resolve-PurviewDataInsightsResult -Response $response -ResourceName 'GetRetentionPolicy' -ValidateRecordEnvelope)
    if ($records.Count) {
        # Validate the complete batch before a downstream command can act on the first row.
        $null = Resolve-PurviewCompliancePipelineIdentity -InputObject @{ value = $records } -ResourceIdProperty 'PolicyId', 'PolicyGuid' -ValidateRetentionIdentity
        $records
    }
}
