function Disconnect-PurviewPortal {
    <#
    .SYNOPSIS
    Clears the current Purview portal connection.

    .EXAMPLE
    Disconnect-PurviewPortal

    Clears the current module connection. Connect again before making another portal request.
    #>
    [CmdletBinding()]
    [OutputType('PurviewPortal.DisconnectResult')]
    param()

    Register-PurviewActiveSessionHeader
    $wasConnected = $null -ne $script:purviewPortalSession
    $script:purviewDisconnectEpoch = [object]::new()
    $script:purviewConnectionRevision = $null
    $script:purviewPortalSession = $null
    $script:purviewPortalConnection = $null
    $script:purviewConnectionIdentity = $null
    $script:purviewRetainedBrowserProfile = $null
    $script:purviewPortalHeaders = @{}
    $script:purviewAccessTokenCache = @{}
    $script:purviewAccessTokenCacheFingerprint = $null

    return [pscustomobject]@{
        PSTypeName   = 'PurviewPortal.DisconnectResult'
        WasConnected = $wasConnected
    }
}
