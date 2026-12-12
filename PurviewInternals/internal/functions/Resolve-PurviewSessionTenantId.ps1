function Resolve-PurviewSessionTenantId {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,
        [string]$TenantId
    )

    if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
        return $TenantId
    }

    if ($WebSession -and -not [object]::ReferenceEquals($WebSession, $script:purviewPortalSession)) {
        return
    }

    if ($script:purviewPortalConnection -and $script:purviewPortalConnection.PSObject.Properties['TenantId']) {
        return [string]$script:purviewPortalConnection.TenantId
    }
}
