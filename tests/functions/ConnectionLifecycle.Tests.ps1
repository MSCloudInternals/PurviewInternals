Describe 'Pending portal connection operations' {
    BeforeEach {
        Disconnect-PurviewPortal | Out-Null
        Mock Invoke-WebRequest -ModuleName PurviewInternals { throw 'Unexpected request' }
    }

    AfterEach {
        Disconnect-PurviewPortal | Out-Null
    }

    It 'rejects a phone sign-in completed after disconnect' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewPhoneSignInAuthentication {
                Disconnect-PurviewPortal | Out-Null
                return 'fixture'
            }
            Mock Complete-PurviewPortalSignIn { throw 'Unexpected completion' }

            { Connect-PurviewPortal -PhoneSignIn -Username fixture@example.invalid -SkipValidation } |
                Should -Throw -ErrorId 'PurviewPortalDisconnected*'
            Should -Invoke Complete-PurviewPortalSignIn -Exactly -Times 0
            $script:purviewPortalSession | Should -BeNullOrEmpty
        }
    }

    It 'preserves a replacement published during passkey sign-in' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewPasskeyAuthentication {
                $null = Connect-PurviewPortal -SccAuth fixture -Xsrf fixture -TenantId replacement -SkipValidation
                $pending = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                foreach ($name in 'sccauth', 'XSRF-TOKEN') {
                    $pending.Cookies.Add([Net.Cookie]::new($name, 'pending', '/', 'purview.microsoft.com'))
                }
                return $pending
            }

            { Connect-PurviewPortal -KeyFilePath 'unused.json' -KeyVaultTenantId '33333333-3333-3333-3333-333333333333' -SkipValidation } |
                Should -Throw -ErrorId 'PurviewPortalConnectionChanged*'
            (Get-PurviewConnection).TenantId | Should -Be 'replacement'
        }
    }

    It 'discards a successful refresh that clears sccauth with <Change>' -ForEach @(
        @{ Change = 'expiry' }
        @{ Change = 'whitespace' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Change = $Change } {
            param($Change)
            $null = Connect-PurviewPortal -SccAuth original -Xsrf original -ClientVersion '1.0.1000.0' -SkipValidation
            $before = $script:purviewPortalSession.Cookies
            $timestamp = $script:purviewPortalConnection.RefreshedAt
            $response = @{ Sent = $false }
            Mock Invoke-PurviewSessionWebRequest {
                $jar = $Request.WebSession.Cookies
                $cookie = $jar.GetCookies('https://purview.microsoft.com/')['sccauth']
                if ($Change -eq 'expiry') { $cookie.Expired = $true }
                else { $cookie.Value = ' ' }
                $jar.Add([Net.Cookie]::new('XSRF-TOKEN', 'changed', '/', 'purview.microsoft.com'))
                $response.Sent = $true
                [pscustomobject]@{ StatusCode = 200; Content = '{"client-version":"1.0.9999.1"}' }
            }
            Mock Invoke-PurviewPortalRequest { throw 'Unexpected discovery' }

            { Update-PurviewConnectionSettings } | Should -Throw -ErrorId 'PurviewConnectionRefreshFailed*'
            $response.Sent | Should -BeTrue
            Should -Invoke Invoke-PurviewPortalRequest -Exactly -Times 0
            [object]::ReferenceEquals($before, $script:purviewPortalSession.Cookies) | Should -BeTrue
            $cookies = $before.GetCookies('https://purview.microsoft.com/')
            $cookies['sccauth'].Value | Should -Be 'original'
            $cookies['XSRF-TOKEN'].Value | Should -Be 'original'
            $script:purviewPortalConnection.RefreshedAt | Should -Be $timestamp
            $script:purviewPortalHeaders['client-version'] | Should -Be '1.0.1000.0'
        }
    }
}

Describe 'Push polling deadline' {
    It 'stops at the deadline during <Stage>' -ForEach @(
        @{ Stage = 'GET sleep'; UseGet = $true; Sends = 0 }
        @{ Stage = 'POST sleep'; UseGet = $false; Sends = 0 }
        @{ Stage = 'GET before fallback'; UseGet = $true; Sends = 1 }
    ) {
        InModuleScope PurviewInternals -Parameters @{ UseGet = $UseGet; Sends = $Sends } {
            param($UseGet, $Sends)
            $clock = @{ Now = [datetime]'2026-01-01' }
            Mock Get-Date { $clock.Now }
            Mock Start-Sleep { $clock.Now = $clock.Now.AddSeconds($Seconds) }
            Mock Invoke-PurviewAuthRestMethod {
                $clock.Now = $clock.Now.AddSeconds(1)
                @{ ErrCode = 500121; Success = $false }
            }
            $params = @{
                SelectedMethod = 'PhoneAppNotification'
                BeginAuth = @{}
                AuthState = @{ fSasEndAuthPostToGetSwitch = $UseGet }
                Session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                Headers = @{}
                EndAuthUri = 'https://login.microsoftonline.com/common/SAS/EndAuth'
                Deadline = $clock.Now.AddSeconds(3 + $Sends)
            }
            { Invoke-PurviewSasPushNotificationPolling @params } | Should -Throw '*timeout expired*'
            $clock.Now | Should -Be $params.Deadline
            Should -Invoke Start-Sleep -Exactly -Times 1
            Should -Invoke Invoke-PurviewAuthRestMethod -Exactly -Times $Sends
        }
    }
}
