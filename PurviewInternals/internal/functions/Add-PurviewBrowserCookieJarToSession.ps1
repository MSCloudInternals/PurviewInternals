function Add-PurviewBrowserCookieJarToSession {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [object[]]$Cookies
    )

    foreach ($cookieRecord in @($Cookies)) {
        if ($null -eq $cookieRecord) {
            continue
        }

        $name = [string]$cookieRecord.name
        $value = [string]$cookieRecord.value
        $domain = [string]$cookieRecord.domain
        $path = [string]$cookieRecord.path

        if ([string]::IsNullOrWhiteSpace($name) -or [string]::IsNullOrWhiteSpace($value) -or [string]::IsNullOrWhiteSpace($domain)) {
            continue
        }

        if ([string]::IsNullOrWhiteSpace($path)) {
            $path = '/'
        }

        $cookie = New-Object System.Net.Cookie($name, $value, $path, $domain)

        if ($cookieRecord.PSObject.Properties['httpOnly']) {
            $cookie.HttpOnly = [bool]$cookieRecord.httpOnly
        }

        if ($cookieRecord.PSObject.Properties['secure']) {
            $cookie.Secure = [bool]$cookieRecord.secure
        }

        if ($cookieRecord.PSObject.Properties['expires']) {
            $expiresValue = [double]$cookieRecord.expires
            if ($expiresValue -gt 0) {
                $cookie.Expires = [DateTimeOffset]::FromUnixTimeSeconds([long][math]::Floor($expiresValue)).UtcDateTime
            }
        }

        $WebSession.Cookies.Add($cookie)
    }
}
