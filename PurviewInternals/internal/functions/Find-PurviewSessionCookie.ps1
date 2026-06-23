function Find-PurviewSessionCookie {
    [CmdletBinding()]
    [OutputType([System.Net.Cookie])]
    param(
        [Parameter(Mandatory)]
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [Parameter(Mandatory)]
        [string]$Name,

        [switch]$EnsurePurviewHost
    )

    $candidateUris = @(
        'https://purview.microsoft.com/',
        'https://compliance.microsoft.com/'
    )

    foreach ($candidateUri in $candidateUris) {
        $cookie = $WebSession.Cookies.GetCookies($candidateUri)[$Name]
        if (-not $cookie -or [string]::IsNullOrWhiteSpace([string]$cookie.Value)) {
            continue
        }

        if ($EnsurePurviewHost -and ($cookie.Domain -notmatch '(^|\.)purview\.microsoft\.com$' -or $cookie.Path -ne '/')) {
            $canonicalCookie = New-Object System.Net.Cookie($cookie.Name, [string]$cookie.Value, '/', 'purview.microsoft.com')
            $canonicalCookie.HttpOnly = $cookie.HttpOnly
            $canonicalCookie.Secure = $cookie.Secure
            if ($cookie.Expires -gt [datetime]::MinValue) {
                $canonicalCookie.Expires = $cookie.Expires
            }

            $WebSession.Cookies.Add($canonicalCookie)
            $cookie = $WebSession.Cookies.GetCookies('https://purview.microsoft.com/')[$Name]
        }

        return $cookie
    }

    return $null
}
