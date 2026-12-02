function Get-PurviewTenantDiscoveryCookieFingerprint {
    param([Microsoft.PowerShell.Commands.WebRequestSession]$WebSession)

    $cookieValue = $null
    foreach ($uri in @(
        'https://purview.microsoft.com/apiproxy/cpm/v1.0/ApplicationUserContext'
        'https://purview.microsoft.com/api/Auth/getToken'
    )) {
        $cookies = $WebSession.Cookies.GetCookies([uri]$uri)
        $effectiveCookie = $cookies['sccauth']
        if (-not $effectiveCookie -or [string]::IsNullOrWhiteSpace($effectiveCookie.Value)) {
            return
        }

        if ($null -eq $cookieValue) {
            $cookieValue = $effectiveCookie.Value
        }
        foreach ($cookie in $cookies) {
            if ([string]::Equals($cookie.Name, 'sccauth', [StringComparison]::OrdinalIgnoreCase) -and
                -not [string]::Equals($cookie.Value, $cookieValue, [StringComparison]::Ordinal)) {
                return
            }
        }
    }

    [Convert]::ToBase64String([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($cookieValue)))
}
