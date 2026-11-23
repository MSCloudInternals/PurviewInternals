function Get-PurviewAccessToken {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]$Resource,

        [string]$ServiceType
    )

    $disconnectEpoch = $script:purviewDisconnectEpoch
    if (-not $script:purviewAccessTokenCache) {
        $script:purviewAccessTokenCache = @{}
    }

    $cacheKey = '{0}|{1}' -f $Resource, $ServiceType
    $cachedToken = $script:purviewAccessTokenCache[$cacheKey]
    if ($cachedToken -and $cachedToken.ExpiresOnUtc -is [datetime] -and $cachedToken.ExpiresOnUtc -gt (Get-Date).ToUniversalTime().AddMinutes(5)) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch
        return $cachedToken
    }

    $path = '/api/Auth/getToken?resource={0}' -f [uri]::EscapeDataString($Resource)
    if ($ServiceType) {
        $path += '&serviceType={0}' -f [uri]::EscapeDataString($ServiceType)
    }

    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch
    $response = Invoke-PurviewPortalRequest -Path $path
    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch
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

    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch
    $script:purviewAccessTokenCache[$cacheKey] = $tokenRecord
    return $tokenRecord
}
