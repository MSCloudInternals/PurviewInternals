Describe 'Find-PurviewSessionCookie' {
    It 'returns and canonicalizes a compliance-hosted cookie for Purview reuse' {
        InModuleScope PurviewInternals {
            $session = New-Object Microsoft.PowerShell.Commands.WebRequestSession
            $session.Cookies.Add((New-Object System.Net.Cookie('sccauth', 'cookie-value', '/', 'compliance.microsoft.com')))

            $cookie = Find-PurviewSessionCookie -WebSession $session -Name 'sccauth' -EnsurePurviewHost

            $cookie.Value | Should -Be 'cookie-value'
            $cookie.Domain | Should -Be 'purview.microsoft.com'
            $session.Cookies.GetCookies('https://purview.microsoft.com/')['sccauth'].Value | Should -Be 'cookie-value'
        }
    }
}
