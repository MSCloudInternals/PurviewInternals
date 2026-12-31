function Get-PurviewRetentionPolicy {
    <#
    .SYNOPSIS
    Gets retention policies from Purview.

    .PARAMETER Location
    Supply a literal mailbox address for Exchange or an absolute HTTPS site URL for
    SharePoint or OneDrive. All three accept a nonzero GUID. Wildcards are unsupported.
    Returns configured scope for up to 100 policies. This does not verify enforcement.

    .PARAMETER Workload
    Select Exchange, SharePoint or OneDrive for location lookup. Requires Location and excludes Raw.

    .PARAMETER IncludePolicyStatus
    Adds Enabled, DistributionStatus and DistributionSyncStatus from the same policy detail
    read to each location assessment. Missing values stay null. These are policy-wide states.

    .PARAMETER Raw
    Returns the original service response for inspection, including errors or ambiguous policy IDs.
    The default listing validates all targets before emitting the first policy.

    .EXAMPLE
    Get-PurviewRetentionPolicy | Select-Object Name, Enabled

    Lists policy names and enabled states. A failed response stops the command before any policies reach the pipeline.

    .EXAMPLE
    Get-PurviewRetentionPolicy -Location 'alex@example.com' -Workload Exchange

    Checks configured mailbox scope. Exclusions take precedence over explicit and All bindings.
    Unknown means incomplete or unresolved evidence. Adaptive scope is unsupported.

    .EXAMPLE
    Get-PurviewRetentionPolicy -Location 'alex@example.com' -Workload Exchange -IncludePolicyStatus

    Shows configured scope alongside policy status. Neither proves enforcement for the mailbox.
    #>
    [CmdletBinding(DefaultParameterSetName = 'List')]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [Parameter(ParameterSetName = 'List')]
        [switch]$Raw,

        [Parameter(Mandatory, ParameterSetName = 'Location')]
        [ValidateNotNullOrWhiteSpace()]
        [string]$Location,

        [Parameter(Mandatory, ParameterSetName = 'Location')]
        [ValidateSet('Exchange', 'SharePoint', 'OneDrive')]
        [string]$Workload,

        [Parameter(ParameterSetName = 'Location')]
        [switch]$IncludePolicyStatus
    )

    if ($PSCmdlet.ParameterSetName -eq 'Location') {
        if ($Location -match '\s' -or (-not (Get-PurviewComplianceAssignedGuid -Value $Location) -and
            -not (Test-PurviewRetentionLiteral -Location $Location -Workload $Workload))) {
            throw 'Specify an Exchange mailbox address, a SharePoint or OneDrive HTTPS site URL, or a nonzero GUID.'
        }
        Get-PurviewRetentionLocationAssessment -Location $Location -Workload $Workload -TenantId $TenantId `
            -IncludePolicyStatus:$IncludePolicyStatus
        return
    }

    $response = Invoke-PurviewRegisteredRoute -Name 'GetRetentionPolicy' -TenantId $TenantId -PreserveJsonArray
    if ($Raw) { return ,$response }
    $records = @(Resolve-PurviewDataInsightsResult -Response $response -ResourceName 'GetRetentionPolicy' -ValidateRecordEnvelope)
    if ($records.Count) {
        # Validate the complete batch before a downstream command can act on the first row.
        $null = Resolve-PurviewCompliancePipelineIdentity -InputObject @{ value = $records } -ResourceIdProperty 'PolicyId', 'PolicyGuid' -ValidateRetentionIdentity
        $records
    }
}
