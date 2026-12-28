function Get-PurviewAuditSearchJob {
    <#
    .SYNOPSIS
    Gets one existing audit search job by its history job ID.

    .DESCRIPTION
    Scans visible history through the terminal page to verify a unique match.
    Returns job metadata only. An incomplete scan, duplicate match or missing
    job raises a terminating error. This command does not read audit events.

    .PARAMETER JobId
    The jobId GUID from a Get-PurviewAuditSearchResult record. The requestId
    field is validated independently and never used for matching.

    .PARAMETER TenantId
    Tenant to use for every history page.

    .PARAMETER PageSize
    Number of jobs to request per page. Defaults to 150.

    .PARAMETER MaxPages
    Maximum pages to read. Defaults to 10, with a limit of 100.

    .EXAMPLE
    Get-PurviewAuditSearchJob -JobId '11111111-1111-4111-8111-111111111111'
    #>
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [object]$JobId,

        [string]$TenantId,

        [ValidateRange(1, 150)]
        [int]$PageSize = 150,

        [ValidateRange(1, 100)]
        [int]$MaxPages = 10
    )

    Find-PurviewAuditSearchJob -JobId $JobId -TenantId $TenantId -PageSize $PageSize -MaxPages $MaxPages
}
