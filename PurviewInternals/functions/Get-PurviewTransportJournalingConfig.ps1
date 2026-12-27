function Get-PurviewTransportJournalingConfig {
    <#
    .SYNOPSIS
    Reads the Exchange transport configuration for journaling.

    .PARAMETER Raw
    Returns the validated Admin API response with its original envelope and array shape.

    .EXAMPLE
    Get-PurviewTransportJournalingConfig | Select-Object VoicemailJournalingEnabled

    Checks whether transport journaling includes voice mail.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    Invoke-PurviewComplianceAdminRead -CmdletName 'Get-TransportConfig' -RefererPath '/datagovernance/journaling' -ClientPage 'Journaling' `
        -TenantId $TenantId -Raw:$Raw -BoundParameters $PSBoundParameters -RecordProperties 'JournalingReportNdrTo', 'VoicemailJournalingEnabled' `
        -ValidateRecordCollection -RequireValueArray -SingletonConfig -ExcludeServiceTypeHeader
}
