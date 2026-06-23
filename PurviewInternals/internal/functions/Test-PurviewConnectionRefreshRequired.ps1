function Test-PurviewConnectionRefreshRequired {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession
    )

    $resolvedSession = if ($WebSession) { $WebSession } else { $script:purviewPortalSession }
    if (-not $resolvedSession) {
        return $true
    }

    $portalCookie = Find-PurviewSessionCookie -WebSession $resolvedSession -Name 'sccauth' -EnsurePurviewHost
    if (-not $portalCookie -or [string]::IsNullOrWhiteSpace([string]$portalCookie.Value)) {
        return $true
    }

    if (-not $script:purviewPortalConnection) {
        return $true
    }

    foreach ($propertyName in @('TenantId', 'ClientVersion', 'ClientPackageVersion')) {
        if (-not $script:purviewPortalConnection.PSObject.Properties[$propertyName]) {
            return $true
        }

        if ([string]::IsNullOrWhiteSpace([string]$script:purviewPortalConnection.$propertyName)) {
            return $true
        }
    }

    return $false
}
