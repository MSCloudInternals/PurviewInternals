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

        Add-PurviewAuthCookie -WebSession $WebSession -Name $name -Value $value -Domain $domain -Path $path -Metadata $cookieRecord
    }
}

function Add-PurviewAuthCookie {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'The isolated script block reads the cookie parameters in this scope.')]
    param(
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,
        [string]$Name,
        [string]$Value,
        [string]$Domain,
        [string]$Path = '/',
        $Metadata
    )

    # CookieException can include the original cookie value.
    $result = @{ Failed = $false }
    $null = {
        $previous = if ($global:Error.Count -gt 0) { $global:Error[0] }
        try {
            $cookie = [Net.Cookie]::new($Name, $Value, $Path, $Domain)
            $cookie.HttpOnly = [bool]$Metadata.httpOnly
            $cookie.Secure = [bool]$Metadata.secure
            $expires = [double]$Metadata.expires
            if ($expires -gt 0) {
                $cookie.Expires = [DateTimeOffset]::FromUnixTimeSeconds([long][math]::Floor($expires)).UtcDateTime
            }
            $WebSession.Cookies.Add($cookie)
        }
        catch { $result.Failed = $true }
        finally { Clear-PurviewAuthErrorHistory -Previous $previous }
    }.InvokeReturnAsIs()
    if ($result.Failed) { throw 'Purview could not import an authentication cookie.' }
}
