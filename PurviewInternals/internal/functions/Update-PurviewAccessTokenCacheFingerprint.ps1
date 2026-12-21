function Update-PurviewAccessTokenCacheFingerprint {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates only the in-memory access token cache fingerprint for the current PowerShell session')]
    param()

    $fingerprint = Get-PurviewIdentityCookieFingerprint -WebSession $script:purviewPortalSession -BrokerOnly
    if ($null -eq $script:purviewAccessTokenCache -or $fingerprint -cne $script:purviewAccessTokenCacheFingerprint) {
        # Replacing the cache also prevents in-flight requests from refilling it after a rotation.
        $script:purviewAccessTokenCache = @{}
        $script:purviewAccessTokenCacheFingerprint = $fingerprint
    }
}
