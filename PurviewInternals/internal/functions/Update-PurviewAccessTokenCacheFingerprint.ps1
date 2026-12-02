function Update-PurviewAccessTokenCacheFingerprint {
    $fingerprint = Get-PurviewIdentityCookieFingerprint -WebSession $script:purviewPortalSession -BrokerOnly
    if ($null -eq $script:purviewAccessTokenCache -or $fingerprint -cne $script:purviewAccessTokenCacheFingerprint) {
        # Replacing the cache also prevents in-flight requests from refilling it after a rotation.
        $script:purviewAccessTokenCache = @{}
        $script:purviewAccessTokenCacheFingerprint = $fingerprint
    }
}
