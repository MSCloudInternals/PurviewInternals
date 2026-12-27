function Get-PurviewConnection {
    <#
    .SYNOPSIS
    Gets the active Purview connection or a shareable local status view.

    .PARAMETER Status
    Returns local connection and retained-profile flags alongside account and resource
    tenant verification status. This view makes no requests or filesystem checks.

    .PARAMETER VerifyIdentity
    Checks identity on the current portal session and returns the status view.
    Compares the Compliance Manager principal with Graph /me and the active portal
    tenant route with Graph /organization. Both Graph calls use a token issued by
    the current portal session. This check uses no separate Graph connection.
    Results describe the active route. A workload-specific tenant override needs
    separate verification. Verification expires when the session is refreshed, replaced or its sign-in cookie changes.

    .EXAMPLE
    Get-PurviewConnection -Status

    Shows local connection and verification status without making a service request.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [switch]$Status,

        [switch]$VerifyIdentity
    )

    if ($Status -or $VerifyIdentity) {
        $connection = $script:purviewPortalConnection
        $session = $script:purviewPortalSession
        $retainedProfile = $script:purviewRetainedBrowserProfile
        $connected = $null -ne $connection -and $null -ne $session
        if ($VerifyIdentity -and $connected) {
            $guard = @{
                Epoch = $script:purviewDisconnectEpoch
                ConnectionRevision = $script:purviewConnectionRevision
            }
            $script:purviewConnectionIdentity = $null
            $evidence = Get-PurviewSessionIdentityEvidence -WebSession $session -Connection $connection -ConnectionGuard $guard
            Assert-PurviewConnectionNotDisconnected @guard
            $script:purviewConnectionIdentity = $evidence
        }
        $identity = $script:purviewConnectionIdentity
        $identityCurrent = $connected -and $null -ne $identity -and
            [object]::ReferenceEquals($identity.Connection, $connection) -and
            [object]::ReferenceEquals($identity.Session, $session) -and
            [object]::ReferenceEquals($identity.Revision, $script:purviewConnectionRevision) -and
            $identity.RefreshedAt -eq $connection.RefreshedAt -and
            $identity.TenantId -eq $connection.TenantId -and
            $null -ne $identity.CookieFingerprint -and
            $identity.CookieFingerprint -ceq (Get-PurviewIdentityCookieFingerprint -WebSession $session)
        return [pscustomobject][ordered]@{
            Connected                 = $connected
            HasRetainedBrowserProfile = $connected -and $null -ne $retainedProfile -and
                [object]::ReferenceEquals($retainedProfile.Connection, $connection) -and
                [object]::ReferenceEquals($retainedProfile.WebSession, $session)
            AccountVerification       = if ($identityCurrent) { $identity.AccountVerification } else { 'Unknown' }
            ResourceTenantVerification = if ($identityCurrent) { $identity.ResourceTenantVerification } else { 'Unknown' }
        }
    }

    return Copy-PurviewJsonValue -Value $script:purviewPortalConnection
}
