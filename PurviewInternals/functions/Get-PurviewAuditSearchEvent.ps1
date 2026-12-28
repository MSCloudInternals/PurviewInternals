function Get-PurviewAuditSearchEvent {
    <#
    .SYNOPSIS
    Reads event metadata for a completed, single-page audit search.

    .DESCRIPTION
    Requires a verified account and tenant on the active portal connection.
    Checks up to ten history pages for a unique job. Validates the entire
    event page against the job count before returning any records. A confirmed
    empty job emits nothing. Incomplete or unsupported results stop the read.

    .PARAMETER JobId
    The nonempty jobId GUID from a visible audit search history row.

    .EXAMPLE
    Get-PurviewAuditSearchEvent -JobId '11111111-1111-4111-8111-111111111111'
    #>
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][object]$JobId)

    $ErrorActionPreference = 'Stop'
    $session = $script:purviewPortalSession
    $guard = @{
        Epoch = $script:purviewDisconnectEpoch
        ConnectionRevision = $script:purviewConnectionRevision
        ConnectionTenantId = Resolve-PurviewSessionTenantId
    }
    $tenant = [guid]::Empty
    if (-not [guid]::TryParse($guard.ConnectionTenantId, [ref]$tenant) -or $tenant -eq [guid]::Empty) {
        throw 'Audit event reads require a valid active tenant.'
    }
    Assert-PurviewAuditReadConnection -Guard $guard -Session $session
    $job = Find-PurviewAuditSearchJob -JobId $JobId -EventGuard $guard -Session $session -TenantId $guard.ConnectionTenantId -Debug:$false -Verbose:$false
    Assert-PurviewAuditReadConnection -Guard $guard -Session $session
    if ($job.JobId -isnot [guid] -or $job.JobId -ne [guid]$JobId -or
        $job.RequestId -isnot [guid] -or $job.RequestId -eq [guid]::Empty -or
        $job.Status -cne 'Succeeded' -or $null -eq $job.CompletedTimeUtc) {
        throw 'Audit event reads require a matching successfully completed job.'
    }
    if ($null -eq $job.TotalItemCount -or $job.TotalItemCount -gt 150) {
        throw 'Audit job count is unknown or exceeds the single-page limit of 150.'
    }

    try {
        $headers = Get-PurviewPageHeader -Page Audit -TenantId $guard.ConnectionTenantId -Debug:$false -Verbose:$false
        Assert-PurviewAuditReadConnection -Guard $guard -Session $session
        # Retain status and headers locally to distinguish HTTP 200 from partial success.
        $response = Invoke-PurviewRegisteredRoute -Name GetAuditRecords -RawResponse `
            -TenantId $guard.ConnectionTenantId -Headers $headers -PlaceholderValues @{ RequestId = $job.RequestId.ToString('D') } `
            -Debug:$false -Verbose:$false
    }
    catch {
        Remove-PurviewRequestErrorRecord -Record $_
        throw [System.IO.IOException]::new('Could not read audit events for the verified connection.')
    }
    Assert-PurviewAuditReadConnection -Guard $guard -Session $session
    $events = ConvertFrom-PurviewAuditEventPage -Response $response -Job $job
    Assert-PurviewAuditReadConnection -Guard $guard -Session $session
    $events
}
