function Get-PurviewRequestTenantQuery {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string]$RequestUri,
        [string]$TenantId
    )

    # Inspect the decoded query without re-encoding opaque values in the original URI.
    $parts = $RequestUri.Split('#', 2)[0].Split('?', 2)
    if ($parts.Count -lt 2) { return }

    $selector = $null
    foreach ($field in $parts[1].Split('&')) {
        $pair = $field.Split('=', 2)
        if ([System.Net.WebUtility]::UrlDecode($pair[0]) -ne 'tenantid') { continue }

        $value = [System.Net.WebUtility]::UrlDecode($pair[1])
        if ($selector -or [string]::IsNullOrWhiteSpace($value) -or $value -match '[\p{Cc}]' -or
            (-not [string]::IsNullOrWhiteSpace($TenantId) -and $value -ne $TenantId)) {
            throw 'Ambiguous or conflicting Purview tenant query selector.'
        }
        $selector = $value
    }
    return $selector
}
