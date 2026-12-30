function Get-PurviewAuditSearchEvent {
    <#
    .SYNOPSIS
    Reads event metadata for a completed audit search.

    .DESCRIPTION
    Requires a verified account and tenant on the active portal connection.
    Checks up to ten history pages for a unique job. Validates the entire
    event set against the job count before returning any records. A confirmed
    empty job emits nothing. Incomplete or unsupported results stop the read.

    .PARAMETER JobId
    The nonempty jobId GUID from a visible audit search history row.

    .PARAMETER MaxPages
    Maximum number of event pages (1 through 20). Each holds up to 150 records. Defaults to one.
    The history lookup has a separate ten-page limit.

    .EXAMPLE
    Get-PurviewAuditSearchEvent -JobId '11111111-1111-4111-8111-111111111111'
    #>
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][object]$JobId,
        [ValidateRange(1, 20)][int]$MaxPages = 1
    )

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
    if ($null -eq $job.TotalItemCount -or $job.TotalItemCount -gt (150 * $MaxPages)) {
        throw 'Audit job count is unknown or exceeds the requested page limit.'
    }

    $requestId = $job.RequestId.ToString('D')
    $expectedUri = "https://purview.microsoft.com/apiproxy/adtsch/auditrecords/${requestId}?pageSize=150"
    $seen = [Collections.Generic.HashSet[guid]]::new()
    $tokens = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $token = $null
    # Capture the whole loop so a later failure cannot emit an earlier page.
    $events = for ($number = 1; $number -le $MaxPages; $number++) {
        try {
            $headers = Get-PurviewPageHeader -Page Audit -TenantId $guard.ConnectionTenantId -Debug:$false -Verbose:$false
            if ($token) { $headers['x-ms-continuationtoken'] = $token }
            Assert-PurviewAuditReadConnection -Guard $guard -Session $session
            $response = Invoke-PurviewRegisteredRoute -Name GetAuditRecords -RawResponse -ExpectedProxyGetUri $expectedUri -AuditEventRequestId $requestId `
                -TenantId $guard.ConnectionTenantId -Headers $headers -PlaceholderValues @{ RequestId = $requestId } `
                -Debug:$false -Verbose:$false
        }
        catch {
            Remove-PurviewRequestErrorRecord -Record $_
            throw [System.IO.IOException]::new('Could not read audit events for the verified connection.')
        }
        Assert-PurviewAuditReadConnection -Guard $guard -Session $session
        $page = ConvertFrom-PurviewAuditEventPage -Response $response -Job $job -Seen $seen
        $page.Events
        $token = $page.Token
        if (-not $token) { break }
        if ($number -eq $MaxPages -or -not $tokens.Add($token)) {
            throw 'Audit event results are incomplete or unsupported. No events were returned.'
        }
    }
    Assert-PurviewAuditReadConnection -Guard $guard -Session $session
    $events
}
