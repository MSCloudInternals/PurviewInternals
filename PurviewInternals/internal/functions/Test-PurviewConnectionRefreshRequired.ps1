function Test-PurviewConnectionRefreshRequired {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [switch]$RequireXsrfCookie
    )

    $resolvedSession = if ($WebSession) { $WebSession } else { $script:purviewPortalSession }
    if (-not $resolvedSession) {
        return $true
    }

    $portalCookie = Find-PurviewSessionCookie -WebSession $resolvedSession -Name 'sccauth' -EnsurePurviewHost
    if (-not $portalCookie -or [string]::IsNullOrWhiteSpace([string]$portalCookie.Value)) {
        return $true
    }

    if ($RequireXsrfCookie -and -not (Find-PurviewSessionCookie -WebSession $resolvedSession -Name 'XSRF-TOKEN' -EnsurePurviewHost)) {
        return $true
    }

    if (-not $script:purviewPortalConnection) {
        return $true
    }

    foreach ($propertyName in @('ClientVersion', 'ClientPackageVersion')) {
        if (-not $script:purviewPortalConnection.PSObject.Properties[$propertyName]) {
            return $true
        }

        if ([string]::IsNullOrWhiteSpace([string]$script:purviewPortalConnection.$propertyName)) {
            return $true
        }
    }

    if ($script:purviewPortalConnection.PSObject.Properties['TenantId'] -and
        -not [string]::IsNullOrWhiteSpace([string]$script:purviewPortalConnection.TenantId)) {
        return $false
    }

    $retry = $script:purviewTenantDiscoveryRetry
    if ($retry -and
        [object]::ReferenceEquals($resolvedSession, $script:purviewPortalSession) -and
        [object]::ReferenceEquals($retry.ConnectionRevision, $script:purviewConnectionRevision) -and
        [string]::Equals($retry.CookieFingerprint, (Get-PurviewTenantDiscoveryCookieFingerprint -WebSession $resolvedSession), [StringComparison]::Ordinal)) {
        $elapsed = (Get-Date -AsUTC) - $retry.AttemptedAtUtc
        return ($elapsed.TotalSeconds -lt 0 -or $elapsed.TotalMinutes -ge 5)
    }

    return $true
}
