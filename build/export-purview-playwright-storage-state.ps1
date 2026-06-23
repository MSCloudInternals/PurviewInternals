param(
    [Parameter()]
    [string]$SccAuth,

    [Parameter()]
    [string]$CookieJarPath,

    [Parameter()]
    [string]$OutputPath = (Join-Path (Join-Path $PSScriptRoot '..\TestResults') 'Artifacts\purview-playwright-storage-state.json'),

    [Parameter()]
    [string]$MetadataPath = (Join-Path (Join-Path $PSScriptRoot '..\TestResults') 'Artifacts\purview-playwright-metadata.json'),

    [Parameter()]
    [string]$TenantId,

    [Parameter()]
    [string]$ClientVersion = '1.0.2774.1'
)

$artifactRoot = Split-Path -Path $OutputPath -Parent
if ($artifactRoot) {
    $null = New-Item -Path $artifactRoot -ItemType Directory -Force
}

if ([string]::IsNullOrWhiteSpace($SccAuth) -and [string]::IsNullOrWhiteSpace($CookieJarPath)) {
    throw 'Provide -SccAuth or -CookieJarPath so Playwright can run with an authenticated Purview portal session.'
}

$resolvedCookieJarPath = $null
$sourceType = 'SccAuth'
$storageCookies = @()
$storageOrigins = @()

if (-not [string]::IsNullOrWhiteSpace($CookieJarPath)) {
    $resolvedCookieJarPath = [string](Resolve-Path -LiteralPath $CookieJarPath)
    $cookieState = Get-Content -LiteralPath $resolvedCookieJarPath -Raw | ConvertFrom-Json -Depth 100
    $candidateCookies = if ($cookieState -is [System.Collections.IEnumerable] -and -not ($cookieState -is [string])) {
        @($cookieState)
    }
    elseif ($cookieState.PSObject.Properties.Name -contains 'cookies') {
        @($cookieState.cookies)
    }
    else {
        throw "Cookie jar '$resolvedCookieJarPath' must be a cookie array or a Playwright storage-state object."
    }

    if ($cookieState.PSObject.Properties.Name -contains 'origins') {
        $storageOrigins = @($cookieState.origins)
    }

    $allowedDomainSuffixes = @(
        'purview.microsoft.com'
        'login.microsoftonline.com'
    )

    $storageCookies = @(
        foreach ($cookie in $candidateCookies) {
            if (-not $cookie) {
                continue
            }

            $domain = [string]$cookie.domain
            if ([string]::IsNullOrWhiteSpace($domain)) {
                continue
            }

            $normalizedDomain = $domain.TrimStart('.').ToLowerInvariant()
            if (-not ($allowedDomainSuffixes | Where-Object { $normalizedDomain.EndsWith($_) })) {
                continue
            }

            $sameSite = switch -Regex ([string]$cookie.sameSite) {
                '^Strict$' { 'Strict'; break }
                '^None$' { 'None'; break }
                default { 'Lax' }
            }

            [ordered]@{
                name     = [string]$cookie.name
                value    = [string]$cookie.value
                domain   = $domain
                path     = if ([string]::IsNullOrWhiteSpace([string]$cookie.path)) { '/' } else { [string]$cookie.path }
                expires  = if ($null -eq $cookie.expires) { -1 } else { [double]$cookie.expires }
                httpOnly = [bool]$cookie.httpOnly
                secure   = [bool]$cookie.secure
                sameSite = $sameSite
            }
        }
    )

    if (-not $storageCookies) {
        throw "Cookie jar '$resolvedCookieJarPath' does not contain any Purview or Entra cookies."
    }

    $sourceType = 'CookieJar'
}
else {
    $storageCookies = @(
        [ordered]@{
            name     = 'sccauth'
            value    = $SccAuth
            domain   = 'purview.microsoft.com'
            path     = '/'
            expires  = -1
            httpOnly = $true
            secure   = $true
            sameSite = 'None'
        }
    )
}

$storageState = [ordered]@{
    cookies = $storageCookies
    origins = $storageOrigins
}

$metadata = [ordered]@{
    GeneratedAt    = (Get-Date).ToUniversalTime().ToString('o')
    PortalHost     = 'purview.microsoft.com'
    TenantId       = $TenantId
    ClientVersion  = $ClientVersion
    StorageState   = $OutputPath
    SourceType     = $sourceType
    SourcePath     = $resolvedCookieJarPath
}

$storageState | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $OutputPath -Encoding UTF8
$metadata | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $MetadataPath -Encoding UTF8

[pscustomobject]@{
    OutputPath   = $OutputPath
    MetadataPath = $MetadataPath
}
