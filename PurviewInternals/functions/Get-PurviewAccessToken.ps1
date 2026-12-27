function Get-PurviewAccessToken {
    <#
    .SYNOPSIS
    Gets an access token for a specified service resource.

    .EXAMPLE
    Get-PurviewAccessToken -Resource 'https://api.purview-service.microsoft.com/' | Select-Object ExpiresOnUtc

    Displays only the expiry time. Keep the returned credential out of logs and transcripts.
    #>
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

    $cacheKey = '{0}|{1}' -f $Resource, $ServiceType
    Assert-PurviewConnectionNotDisconnected @guard
    Update-PurviewAccessTokenCacheFingerprint
    $cache = $script:purviewAccessTokenCache
    $cachedToken = $cache[$cacheKey]
    if ($script:purviewAccessTokenCacheFingerprint -and $cachedToken -and
        $cachedToken.ExpiresOnUtc -is [datetime] -and
        $cachedToken.ExpiresOnUtc -gt (Get-Date).ToUniversalTime().AddMinutes(5)) {
        Assert-PurviewConnectionNotDisconnected @guard
        return Copy-PurviewJsonValue -Value $cachedToken
    }

    $path = '/api/Auth/getToken?resource={0}' -f [uri]::EscapeDataString($Resource)
    if ($ServiceType) {
        $path += '&serviceType={0}' -f [uri]::EscapeDataString($ServiceType)
    }

    Assert-PurviewConnectionNotDisconnected @guard
    try {
        $response = Invoke-PurviewPortalRequest -Path $path -ConnectionGuard $guard
        Assert-PurviewConnectionNotDisconnected @guard -AfterDispatch
        Update-PurviewAccessTokenCacheFingerprint
        $tokenMetadata = Get-PurviewJwtTokenDetail -AccessToken $response.Token

        $tokenRecord = [pscustomobject]@{
            PSTypeName   = 'PurviewPortal.AccessToken'
            Resource     = $Resource
            ServiceType  = $ServiceType
            AccessToken  = $response.Token
            NotAfter     = $response.NotAfter
            TenantId     = $tokenMetadata.TenantId
            Audience     = $tokenMetadata.Audience
            Username     = $tokenMetadata.Username
            ExpiresOnUtc = $tokenMetadata.ExpiresOnUtc
        }
    }
    finally {
        if ([object]::ReferenceEquals($guard.Epoch, $script:purviewDisconnectEpoch) -and
            [object]::ReferenceEquals($guard.ConnectionRevision, $script:purviewConnectionRevision)) {
            Update-PurviewAccessTokenCacheFingerprint
        }
    }

    Assert-PurviewConnectionNotDisconnected @guard -AfterDispatch
    if ($script:purviewAccessTokenCacheFingerprint -and [object]::ReferenceEquals($cache, $script:purviewAccessTokenCache)) {
        $cache[$cacheKey] = $tokenRecord
    }
    return Copy-PurviewJsonValue -Value $tokenRecord
}
