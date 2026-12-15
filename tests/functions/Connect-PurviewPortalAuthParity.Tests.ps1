Describe 'Connect-PurviewPortal unified authentication parity' {
    BeforeAll {
        $script:moduleRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..\PurviewInternals')).Path
        Import-Module (Join-Path $script:moduleRoot 'PurviewInternals.psd1') -Force
    }

    AfterEach {
        Disconnect-PurviewPortal -ErrorAction SilentlyContinue | Out-Null
    }

    Context 'Parameter set dispatch' {
        It 'supports explicit -Browser and -BrowserSignIn switches' {
            InModuleScope PurviewInternals {
                Mock Connect-PurviewPortalByBrowser {
                    param($Username, $TenantId)
                    [pscustomobject]@{ Username = $Username; TenantId = $TenantId; AuthFlow = 'BrowserSignIn' }
                }

                $r1 = Connect-PurviewPortal -Browser -Username 'admin@contoso.com'
                $r2 = Connect-PurviewPortal -BrowserSignIn -Username 'admin2@contoso.com'

                $r1.Username | Should -Be 'admin@contoso.com'
                $r2.Username | Should -Be 'admin2@contoso.com'
                Should -Invoke Connect-PurviewPortalByBrowser -Times 2 -Exactly
            }
        }

        It 'forwards optional -Xsrf on Manual without priming GET' {
            InModuleScope PurviewInternals {
                Mock Invoke-PurviewCookiePrimingRequest { throw 'Should not prime when -Xsrf is supplied' }

                $conn = Connect-PurviewPortal -SccAuth 'scc-manual-token' -Xsrf 'xsrf-manual-token' -SkipValidation
                $conn.PortalHost | Should -Be 'purview.microsoft.com'
                $conn.Source | Should -Be 'PortalCookies'
                Should -Invoke Invoke-PurviewCookiePrimingRequest -Times 0 -Exactly

                $cookies = $script:purviewPortalSession.Cookies.GetCookies('https://purview.microsoft.com/')
                $cookies['sccauth'].Value | Should -Be 'scc-manual-token'
                $cookies['XSRF-TOKEN'].Value | Should -Be 'xsrf-manual-token'
            }
        }

        It 'rejects empty or invalid -Xsrf on Manual' {
            InModuleScope PurviewInternals {
                { Connect-PurviewPortal -SccAuth 'scc-token' -Xsrf '   ' -SkipValidation } | Should -Throw '*XSRF value is empty*'
                { Connect-PurviewPortal -SccAuth 'scc-token' -Xsrf "bad`r`nvalue" -SkipValidation } | Should -Throw '*XSRF value is invalid*'
            }
        }

        It 'connects with plain-text -EstsAuthCookieValue including pipeline input' {
            InModuleScope PurviewInternals {
                Mock Invoke-WebRequest { [pscustomobject]@{ StatusCode = 200; Content = '' } }
                Mock Complete-PurviewPortalSignIn {
                    param($WebSession)
                    $WebSession.Cookies.Add([System.Net.Cookie]::new('sccauth', 'scc-from-ests', '/', 'purview.microsoft.com'))
                    $WebSession.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'xsrf-from-ests', '/', 'purview.microsoft.com'))
                    return $WebSession
                }

                $conn = 'ests-cookie-plain' | Connect-PurviewPortal -SkipValidation
                $conn.PortalHost | Should -Be 'purview.microsoft.com'
                $conn.Source | Should -Be 'ESTSAUTHPERSISTENT'
                $conn.AuthFlow | Should -Be 'EstsCookie'
                Should -Invoke Complete-PurviewPortalSignIn -Times 1 -Exactly
            }
        }

        It 'connects with -SecureEstsAuthCookieValue' {
            InModuleScope PurviewInternals {
                Mock Invoke-WebRequest { [pscustomobject]@{ StatusCode = 200; Content = '' } }
                Mock Complete-PurviewPortalSignIn {
                    param($WebSession)
                    $WebSession.Cookies.Add([System.Net.Cookie]::new('sccauth', 'scc-from-secure-ests', '/', 'purview.microsoft.com'))
                    $WebSession.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'xsrf-from-secure-ests', '/', 'purview.microsoft.com'))
                    return $WebSession
                }

                $sec = ConvertTo-SecureString 'ests-cookie-secure' -AsPlainText -Force
                $conn = Connect-PurviewPortal -SecureEstsAuthCookieValue $sec -SkipValidation
                $conn.PortalHost | Should -Be 'purview.microsoft.com'
                $conn.Source | Should -Be 'ESTSAUTHPERSISTENT'
                $conn.AuthFlow | Should -Be 'EstsCookie'
                Should -Invoke Complete-PurviewPortalSignIn -Times 1 -Exactly
            }
        }

        It 'dispatches -Credential with MFA parameters to Invoke-PurviewCredentialAuthentication' {
            InModuleScope PurviewInternals {
                Mock Invoke-PurviewCredentialAuthentication {
                    param($Username, $Password, $TotpSecret, $MfaMethod, $TenantId)
                    $s = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                    New-PurviewEstsAuthenticationResult -WebSession $s -EstsAuthCookieValue 'ests-cred'
                }
                Mock Complete-PurviewPortalSignIn {
                    param($WebSession)
                    $WebSession.Cookies.Add([System.Net.Cookie]::new('sccauth', 'scc-cred', '/', 'purview.microsoft.com'))
                    $WebSession.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'xsrf-cred', '/', 'purview.microsoft.com'))
                    return $WebSession
                }

                $cred = [PSCredential]::new('admin@contoso.com', (ConvertTo-SecureString 'P@ss!' -AsPlainText -Force))
                $conn = Connect-PurviewPortal -Credential $cred -TotpSecret 'JBSWY3DPEHPK3PXP' -MfaMethod 'PhoneAppOTP' -TenantId '11111111-1111-1111-1111-111111111111' -SkipValidation
                $conn.PortalHost | Should -Be 'purview.microsoft.com'
                $conn.Source | Should -Be 'ESTSAUTHPERSISTENT'
                $conn.AuthFlow | Should -Be 'Credential'
                Should -Invoke Invoke-PurviewCredentialAuthentication -Times 1 -Exactly -ParameterFilter {
                    $Username -eq 'admin@contoso.com' -and $TotpSecret -eq 'JBSWY3DPEHPK3PXP' -and $MfaMethod -eq 'PhoneAppOTP' -and $TenantId -eq '11111111-1111-1111-1111-111111111111'
                }
            }
        }

        It 'dispatches -Username and -Password (CredentialExplicit) to Invoke-PurviewCredentialAuthentication' {
            InModuleScope PurviewInternals {
                Mock Invoke-PurviewCredentialAuthentication {
                    $s = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                    New-PurviewEstsAuthenticationResult -WebSession $s -EstsAuthCookieValue 'ests-cred-explicit'
                }
                Mock Complete-PurviewPortalSignIn {
                    param($WebSession)
                    $WebSession.Cookies.Add([System.Net.Cookie]::new('sccauth', 'scc-cred-exp', '/', 'purview.microsoft.com'))
                    $WebSession.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'xsrf-cred-exp', '/', 'purview.microsoft.com'))
                    return $WebSession
                }

                $pw = ConvertTo-SecureString 'P@ss!' -AsPlainText -Force
                $conn = Connect-PurviewPortal -Username 'admin@contoso.com' -Password $pw -SkipValidation
                $conn.PortalHost | Should -Be 'purview.microsoft.com'
                $conn.AuthFlow | Should -Be 'Credential'
                Should -Invoke Invoke-PurviewCredentialAuthentication -Times 1 -Exactly
            }
        }

        It 'dispatches -TemporaryAccessPass / -TAP and resolves tenant when omitted' {
            InModuleScope PurviewInternals {
                Mock Resolve-PurviewTenantIdFromUsername { '22222222-2222-2222-2222-222222222222' }
                Mock Invoke-PurviewTemporaryAccessPassAuthentication {
                    param($Username, $TemporaryAccessPass, $TenantId)
                    $s = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                    New-PurviewEstsAuthenticationResult -WebSession $s -EstsAuthCookieValue 'ests-tap'
                }
                Mock Complete-PurviewPortalSignIn {
                    param($WebSession)
                    $WebSession.Cookies.Add([System.Net.Cookie]::new('sccauth', 'scc-tap', '/', 'purview.microsoft.com'))
                    $WebSession.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'xsrf-tap', '/', 'purview.microsoft.com'))
                    return $WebSession
                }

                $tap = ConvertTo-SecureString 'TAP-123456' -AsPlainText -Force
                $conn = Connect-PurviewPortal -Username 'admin@contoso.com' -TAP $tap -SkipValidation
                $conn.PortalHost | Should -Be 'purview.microsoft.com'
                $conn.AuthFlow | Should -Be 'TemporaryAccessPass'
                Should -Invoke Resolve-PurviewTenantIdFromUsername -Times 1 -Exactly
                Should -Invoke Invoke-PurviewTemporaryAccessPassAuthentication -Times 1 -Exactly -ParameterFilter {
                    $TenantId -eq '22222222-2222-2222-2222-222222222222'
                }
            }
        }

        It 'dispatches -PhoneSignIn to Invoke-PurviewPhoneSignInAuthentication' {
            InModuleScope PurviewInternals {
                Mock Invoke-PurviewPhoneSignInAuthentication {
                    param($Username, $TimeoutSeconds)
                    $s = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                    New-PurviewEstsAuthenticationResult -WebSession $s -EstsAuthCookieValue 'ests-phone'
                }
                Mock Complete-PurviewPortalSignIn {
                    param($WebSession)
                    $WebSession.Cookies.Add([System.Net.Cookie]::new('sccauth', 'scc-phone', '/', 'purview.microsoft.com'))
                    $WebSession.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'xsrf-phone', '/', 'purview.microsoft.com'))
                    return $WebSession
                }

                $conn = Connect-PurviewPortal -Username 'admin@contoso.com' -PhoneSignIn -TimeoutSeconds 90 -SkipValidation
                $conn.PortalHost | Should -Be 'purview.microsoft.com'
                $conn.AuthFlow | Should -Be 'PhoneSignIn'
                Should -Invoke Invoke-PurviewPhoneSignInAuthentication -Times 1 -Exactly -ParameterFilter {
                    $Username -eq 'admin@contoso.com' -and $TimeoutSeconds -eq 90
                }
            }
        }

        It 'dispatches -KeyFilePath to Invoke-PurviewPasskeyAuthentication and publishes portal session' {
            InModuleScope PurviewInternals {
                Mock Invoke-PurviewPasskeyAuthentication {
                    param($KeyFilePath, $KeyVaultTenantId, $TenantId)
                    $s = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                    $s.Cookies.Add([System.Net.Cookie]::new('sccauth', 'scc-passkey', '/', 'purview.microsoft.com'))
                    $s.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'xsrf-passkey', '/', 'purview.microsoft.com'))
                    return $s
                }

                $conn = Connect-PurviewPortal -KeyFilePath '/tmp/fake.passkey.json' -KeyVaultTenantId '33333333-3333-3333-3333-333333333333' -SkipValidation
                $conn.PortalHost | Should -Be 'purview.microsoft.com'
                $conn.Source | Should -Be 'PortalCookies'
                $conn.AuthFlow | Should -Be 'SoftwarePasskey'
                Should -Invoke Invoke-PurviewPasskeyAuthentication -Times 1 -Exactly -ParameterFilter {
                    $KeyFilePath -eq '/tmp/fake.passkey.json' -and $KeyVaultTenantId -eq '33333333-3333-3333-3333-333333333333'
                }
            }
        }
    }

    Context 'Purview portal login state and sign-in completion' {
        It 'extracts authorize URL and parses $Config in Get-PurviewPortalLoginState' {
            InModuleScope PurviewInternals {
                Mock Invoke-WebRequest {
                    param($Uri)
                    if ($Uri -like 'https://purview.microsoft.com/*') {
                        return [pscustomobject]@{
                            StatusCode = 302
                            Headers    = @{ Location = 'https://login.microsoftonline.com/common/oauth2/authorize?client_id=80ccca67-54bd-44ab-8625-4b79c4dc7775&redirect_uri=https%3A%2F%2Fpurview.microsoft.com%2F' }
                        }
                    }
                    return [pscustomobject]@{
                        StatusCode = 200
                        Content    = '<script>$Config={"sFT":"ft-1","canary":"can-1","sCtx":"ctx-1","urlPost":"/common/login"};</script>'
                    }
                }

                $ws = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                $state = Get-PurviewPortalLoginState -WebSession $ws -Username 'admin@contoso.com' -TenantId '44444444-4444-4444-4444-444444444444'
                $state.LoginUrl | Should -Match 'https://login\.microsoftonline\.com/44444444-4444-4444-4444-444444444444/oauth2/authorize'
                $state.LoginUrl | Should -Match 'login_hint=admin%40contoso\.com'
                $state.Config.sFT | Should -Be 'ft-1'
            }
        }

        It 'posts form fields to purview.microsoft.com and verifies sccauth in Complete-PurviewPortalSignIn' {
            InModuleScope PurviewInternals {
                Mock Invoke-WebRequest {
                    param($Uri, $Method, $WebSession, $Body)
                    if ($Method -eq 'Get' -and $Uri -like 'https://purview.microsoft.com/*') {
                        return [pscustomobject]@{
                            StatusCode = 302
                            Headers    = @{ Location = 'https://login.microsoftonline.com/common/oauth2/authorize?client_id=80ccca67-54bd-44ab-8625-4b79c4dc7775' }
                        }
                    }
                    if ($Method -eq 'Get' -and $Uri -like 'https://login.microsoftonline.com/*') {
                        return [pscustomobject]@{
                            StatusCode = 200
                            Content    = '<form method="POST" action="https://purview.microsoft.com/"><input type="hidden" name="code" value="c1" /><input type="hidden" name="id_token" value="t1" /><input type="hidden" name="state" value="s1" /><input type="hidden" name="session_state" value="ss1" /></form>'
                        }
                    }
                    if ($Method -eq 'Post' -and $Uri -eq 'https://purview.microsoft.com/') {
                        $Body['code'] | Should -Be 'c1'
                        $Body['id_token'] | Should -Be 't1'
                        $WebSession.Cookies.Add([System.Net.Cookie]::new('sccauth', 'scc-final', '/', 'purview.microsoft.com'))
                        return [pscustomobject]@{ StatusCode = 200; Content = '<html></html>' }
                    }
                    throw "Unexpected request: $Method $Uri"
                }

                $ws = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                $result = Complete-PurviewPortalSignIn -WebSession $ws
                $result.Cookies.GetCookies('https://purview.microsoft.com/')['sccauth'].Value | Should -Be 'scc-final'
            }
        }

        It 'rejects an unexpected callback before submitting the form' {
            InModuleScope PurviewInternals {
                Mock Invoke-WebRequest { throw 'Unexpected network call.' }
                $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                $fields = @{ code = 'code'; id_token = 'token'; state = 'state'; session_state = 'session' }
                { Complete-PurviewPortalSignIn -WebSession $session -InitialHiddenFields $fields -InitialFormAction 'https://example.invalid/' } |
                    Should -Throw '*unexpected Purview callback destination*'
                Should -Invoke Invoke-WebRequest -Exactly -Times 0
            }
        }

        It 'accepts a cookie set on the callback response without following the redirect' {
            InModuleScope PurviewInternals {
                Mock Invoke-WebRequest {
                    $WebSession.Cookies.Add([System.Net.Cookie]::new('sccauth', 'scc-final', '/', 'purview.microsoft.com'))
                    throw [System.Management.Automation.ErrorRecord]::new(
                        [InvalidOperationException]::new('Redirect limit reached.'),
                        'MaximumRedirectExceeded', 'InvalidOperation', $null)
                }
                $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                $fields = @{ code = 'code'; id_token = 'token'; state = 'state'; session_state = 'session' }
                $result = Complete-PurviewPortalSignIn -WebSession $session -InitialHiddenFields $fields
                $result.Cookies.GetCookies('https://purview.microsoft.com/')['sccauth'].Value | Should -Be 'scc-final'
                Should -Invoke Invoke-WebRequest -Exactly -Times 1 -ParameterFilter {
                    $Method -eq 'Post' -and $Uri -eq 'https://purview.microsoft.com/' -and
                    $MaximumRedirection -eq 0 -and $SkipHttpErrorCheck
                }
            }
        }

        It 'throws a redacted diagnostic when authorize fails with a service error code' {
            InModuleScope PurviewInternals {
                Mock Invoke-WebRequest {
                    param($Uri)
                    if ($Uri -like 'https://purview.microsoft.com/*') {
                        return [pscustomobject]@{
                            StatusCode = 302
                            Headers    = @{ Location = 'https://login.microsoftonline.com/common/oauth2/authorize?client_id=80ccca67-54bd-44ab-8625-4b79c4dc7775' }
                        }
                    }
                    return [pscustomobject]@{
                        StatusCode = 200
                        Content    = '<script>$Config={"sErrorCode":"50058"};</script>'
                    }
                }

                $ws = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                { Complete-PurviewPortalSignIn -WebSession $ws } | Should -Throw '*Service error code: 50058*'
            }
        }
    }
}
