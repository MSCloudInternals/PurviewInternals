function Get-PurviewConnection {
    <#
    .SYNOPSIS
    Gets the active Purview connection or a shareable local status view.

    .PARAMETER Status
    Returns local connection and retained-profile flags alongside account and resource
    tenant verification status. This view makes no requests or filesystem checks.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([switch]$Status)

    if ($Status) {
        $connection = $script:purviewPortalConnection
        $session = $script:purviewPortalSession
        $profile = $script:purviewRetainedBrowserProfile
        $connected = $null -ne $connection -and $null -ne $session
        return [pscustomobject][ordered]@{
            Connected                 = $connected
            HasRetainedBrowserProfile = $connected -and $null -ne $profile -and
                [object]::ReferenceEquals($profile.Connection, $connection) -and
                [object]::ReferenceEquals($profile.WebSession, $session)
            AccountVerification       = 'Unknown'
            ResourceTenantVerification = 'Unknown'
        }
    }

    return $script:purviewPortalConnection
}
