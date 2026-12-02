function Get-PurviewAccessToken {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]$Resource,

        [string]$ServiceType
    )

    $guard = @{
        Epoch = $script:purviewDisconnectEpoch
        ConnectionRevision = $script:purviewConnectionRevision
    }
    if (-not $script:purviewAccessTokenCache) {
        $script:purviewAccessTokenCache = @{}
    }

    $cacheKey = '{0}|{1}' -f $Resource, $ServiceType
    $fingerprint = Get-PurviewIdentityCookieFingerprint -WebSession $script:purviewPortalSession -BrokerOnly
    $cachedEntry = $script:purviewAccessTokenCache[$cacheKey]
    if ($cachedEntry -is [hashtable] -and $fingerprint -and $fingerprint -ceq $cachedEntry.CookieFingerprint) {
        $cachedToken = $cachedEntry.TokenRecord
        if ($cachedToken.ExpiresOnUtc -is [datetime] -and
            $cachedToken.ExpiresOnUtc -gt (Get-Date).ToUniversalTime().AddMinutes(5)) {
            Assert-PurviewConnectionNotDisconnected @guard
            return $cachedToken
        }
    }

    $path = '/api/Auth/getToken?resource={0}' -f [uri]::EscapeDataString($Resource)
    if ($ServiceType) {
        $path += '&serviceType={0}' -f [uri]::EscapeDataString($ServiceType)
    }

    Assert-PurviewConnectionNotDisconnected @guard
    $response = Invoke-PurviewPortalRequest -Path $path -ConnectionGuard $guard
    Assert-PurviewConnectionNotDisconnected @guard -AfterDispatch
    $tokenMetadata = Get-PurviewJwtTokenDetail -AccessToken $response.Token

    $tokenRecord = [pscustomobject]@{
        Resource     = $Resource
        ServiceType  = $ServiceType
        AccessToken  = $response.Token
        NotAfter     = $response.NotAfter
        TenantId     = $tokenMetadata.TenantId
        Audience     = $tokenMetadata.Audience
        Username     = $tokenMetadata.Username
        ExpiresOnUtc = $tokenMetadata.ExpiresOnUtc
    }

    $currentFingerprint = Get-PurviewIdentityCookieFingerprint -WebSession $script:purviewPortalSession -BrokerOnly
    Assert-PurviewConnectionNotDisconnected @guard -AfterDispatch
    if ($fingerprint -and $fingerprint -ceq $currentFingerprint) {
        $script:purviewAccessTokenCache[$cacheKey] = @{
            CookieFingerprint = $fingerprint
            TokenRecord = $tokenRecord
        }
    }
    return $tokenRecord
}
