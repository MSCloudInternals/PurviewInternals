Describe 'Purview authentication transport' {
    InModuleScope PurviewInternals {
        It 'decodes form query values and preserves repeated parameters' {
            $query = ConvertFrom-PurviewAuthQueryString '?name=first+last&Name=x%2By&encoded=a%26b%3Dc&empty='
            $query.GetValues('name').Count | Should -Be 2
            $query.GetValues('name')[0] | Should -Be 'first last'
            $query.GetValues('name')[1] | Should -Be 'x+y'
            $query['encoded'] | Should -Be 'a&b=c'
            $query['empty'] | Should -Be ''
        }

        It 'checks Location only for redirect status <Status>' -ForEach @(
            @{ Status = 302; Redirect = $true }
            @{ Status = 307; Redirect = $true }
            @{ Status = 304; Redirect = $false }
            @{ Status = 200; Redirect = $false }
            @{ Status = $null; Redirect = $false }
            @{ Status = 400; Redirect = $false }
        ) {
            [bool](Get-PurviewResponseLocation @{ StatusCode = $Status; Headers = @{ Location = '/next' } }) |
                Should -Be $Redirect
        }

        It 'only returns HTTP <Status> on explicit opt-in' -ForEach @(
            @{ Status = 400 }
            @{ Status = 503 }
        ) {
            $script:transportStatus = $Status
            Mock Invoke-WebRequest { @{ StatusCode = $script:transportStatus; Content = 'private details' } }
            { Invoke-PurviewRedirectCapturingWebRequest -Uri 'https://login.microsoftonline.com/' -Method Get } |
                Should -Throw "*HTTP $Status*"
            $response = Invoke-PurviewRedirectCapturingWebRequest -Uri 'https://login.microsoftonline.com/' -Method Get -AllowHttpErrorResponse
            $response.StatusCode | Should -Be $Status
            Should -Invoke Invoke-WebRequest -Times 2 -Exactly -ParameterFilter { $SkipHttpErrorCheck -and $MaximumRedirection -eq 0 }
        }

        It 'keeps a transport error out of both error streams' {
            Mock Invoke-WebRequest { throw 'HTTP 403 bearer-transport-fixture' }
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $observedErrors = @()
            try { Get-PurviewPortalLoginState -WebSession $session -ErrorVariable observedErrors }
            catch { $_.Exception.Message | Should -Match 'HTTP 403' }
            ($observedErrors | Out-String) | Should -Not -Match 'bearer-transport-fixture'
            ($global:Error | Out-String) | Should -Not -Match 'bearer-transport-fixture'
        }

        It 'redacts an ordinary Browser ESTS fallback transport error' {
            Mock Invoke-PurviewSessionWebRequest { throw 'private-browser-fallback-fixture' }
            $observedErrors = @()
            try { Connect-PurviewAuthArtifactSet -EstsAuthCookieValue 'fixture' -ErrorVariable observedErrors }
            catch { $_.Exception.Message | Should -Match 'bootstrap from the ESTS cookie' }
            ($observedErrors | Out-String) | Should -Not -Match 'private-browser-fallback-fixture'
            ($global:Error | Out-String) | Should -Not -Match 'private-browser-fallback-fixture'
        }

        It 'refuses to replay a passkey assertion on HTTP <Status>' -ForEach @(
            @{ Status = 307 }
            @{ Status = 308 }
        ) {
            $script:transportStatus = $Status
            Mock Invoke-WebRequest { @{ StatusCode = $script:transportStatus; Headers = @{ Location = '/redirect' } } }
            { Invoke-PurviewPasskeyLoginRequest -Uri 'https://login.microsoftonline.com/common/login' -Method Post -Body @{ assertion = 'fixture' } -Session @{} } |
                Should -Throw '*POST-preserving*'
            Should -Invoke Invoke-WebRequest -Exactly -Times 1
        }

        It 'rejects untrusted Entra URI <Uri>' -ForEach @(
            @{ Uri = 'http://login.microsoftonline.com/' }
            @{ Uri = 'https://login.microsoftonline.com:444/' }
            @{ Uri = 'https://user@login.microsoftonline.com/' }
            @{ Uri = 'https://login.microsoftonline.com.example.test/' }
        ) {
            { Assert-PurviewPasskeyEntraUri $Uri } | Should -Throw '*Untrusted*'
        }
    }
}

Describe 'Purview MFA validation' {
    InModuleScope PurviewInternals {
        It 'computes the RFC 6238 SHA1 vector from a normalized Base32 secret' {
            $secret = "gez dgnbvgy3tqojq`ngezdgnbvgy3tqojq"
            Get-PurviewTotpCode -Secret $secret -Digits 8 -Timestamp ([DateTimeOffset]::FromUnixTimeSeconds(59)) | Should -Be '94287082'
        }

        It 'rejects malformed Base32 <Secret>' -ForEach @(
            @{ Secret = 'AA=' }
            @{ Secret = 'A' }
            @{ Secret = 'AAA' }
            @{ Secret = 'AAAAAA' }
            @{ Secret = 'AB======' }
            @{ Secret = 'ABC0' }
            @{ Secret = 'AA=AAAAA' }
        ) {
            { Get-PurviewTotpCode -Secret $Secret } | Should -Throw '*Base32*'
        }

        It 'blocks cookie handoff while <Page> is pending' -ForEach @(
            @{ Page = 'ConvergedTFA' }
            @{ Page = 'MfaInterrupt' }
            @{ Page = 'UnhandledInterrupt' }
        ) {
            { Assert-PurviewAuthenticationComplete -AuthState @{ pgid = $Page } } | Should -Throw '*still requires an interaction*'
        }

        It 'blocks credential handoff when ProcessAuth leaves MFA pending despite an ESTS cookie' {
            Mock Get-PurviewPortalLoginState {
                @{ Config = @{ urlPost = '/common/login'; sFT = 'flow' } }
            }
            Mock Invoke-WebRequest {
                $WebSession.Cookies.Add([Net.Cookie]::new('ESTSAUTH', 'fixture', '/', 'login.microsoftonline.com'))
                @{ StatusCode = 200; Content = '{"pgid":"ConvergedTFA"}' }
            }
            Mock Select-PurviewMfaMethod { 'PhoneAppOTP' }
            Mock Get-PurviewSupportedMfaOption { [pscustomobject]@{ Id = 'PhoneAppOTP' } }
            Mock Invoke-PurviewSasBeginAuth { @{ Success = $true; SessionId = 'fixture' } }
            Mock Invoke-RestMethod { @{ Success = $true; ResultValue = 'AuthenticationSucceeded' } }
            Mock Invoke-PurviewSasProcessAuth { @{ Outcome = @{ AuthState = @{ pgid = 'ConvergedTFA' } } } }
            $password = [Net.NetworkCredential]::new('', 'fixture').SecurePassword
            { Invoke-PurviewCredentialAuthentication -Username 'offline@example.test' -Password $password -TotpSecret 'JBSWY3DPEHPK3PXP' } | Should -Throw '*still requires an interaction*'
        }

        It 'blocks phone handoff when approval returns an MFA page and an ESTS cookie' {
            Mock Get-PurviewPortalLoginState {
                @{ LoginUrl = 'https://login.microsoftonline.com/'; Config = @{ pgid = 'ConvergedTFA' } }
            }
            Mock Test-PurviewPhoneSignInSasReady { $true }
            Mock Invoke-PurviewPhoneSignInSasAuthentication {
                $Session.Cookies.Add([Net.Cookie]::new('ESTSAUTH', 'fixture', '/', 'login.microsoftonline.com'))
                @{ Outcome = @{ AuthState = @{ pgid = 'ConvergedTFA' } } }
            }
            { Invoke-PurviewPhoneSignInAuthentication -Username 'offline@example.test' } | Should -Throw '*still requires an interaction*'
        }

        It 'blocks an approved RemoteNGC session when the final login still requires MFA' {
            Mock Get-PurviewPortalLoginState {
                @{ LoginUrl = 'https://login.microsoftonline.com/'; Response = @{ InputFields = @() }; Config = @{ urlGetOneTimeCode = '/device' } }
            }
            Mock Test-PurviewPhoneSignInSasReady { $false }
            Mock Invoke-PurviewPhoneSignInGetCredentialType { @{ FlowToken = 'fixture' } }
            Mock Get-PurviewPhoneSignInRemoteNgcState { @{ SessionIdentifier = 'fixture' } }
            Mock Invoke-PurviewPhoneSignInStartRemoteNgcChallenge { @{ SessionIdentifier = 'fixture'; FlowToken = 'fixture' } }
            Mock Invoke-PurviewPhoneSignInPollSession {}
            Mock Invoke-PurviewPhoneSignInSubmitApprovedSession {
                $Session.Cookies.Add([Net.Cookie]::new('ESTSAUTH', 'fixture', '/', 'login.microsoftonline.com'))
                @{ AuthState = @{ pgid = 'ConvergedTFA' } }
            }
            { Invoke-PurviewPhoneSignInAuthentication -Username 'offline@example.test' } | Should -Throw '*still requires an interaction*'
        }

    }
}

Describe 'Tracked software passkey counter' {
    InModuleScope PurviewInternals {
        BeforeEach {
            $script:keyFile = Join-Path $TestDrive "$([guid]::NewGuid()).json"
            [IO.File]::WriteAllText($script:keyFile, '{}')
            $script:counterFile = $script:keyFile + '.browser-counter'
        }

        It 'leaves an untracked credential alone for counter <Value>' -ForEach @(
            @{ Value = $null }
            @{ Value = '0' }
        ) {
            if ($null -ne $Value) { [IO.File]::WriteAllText($script:counterFile, $Value) }
            Lock-PurviewPasskeyCounter -KeyFilePath $script:keyFile -SignCount 12 | Should -BeNullOrEmpty
            Test-Path -LiteralPath ($script:counterFile + '.lock') | Should -BeFalse
        }

        It 'atomically advances the greater counter and holds the lock until disposal' {
            [IO.File]::WriteAllText($script:counterFile, '3')
            $previousFile = [IO.File]::Open($script:counterFile, 'Open', 'Read', [IO.FileShare]'ReadWrite, Delete')
            $previousReader = [IO.StreamReader]::new($previousFile)
            try {
                $reservation = Lock-PurviewPasskeyCounter -KeyFilePath $script:keyFile -SignCount 7
                try {
                    $reservation.Count | Should -Be 8
                    $previousReader.ReadToEnd() | Should -Be '3'
                    [IO.File]::ReadAllText($script:counterFile) | Should -Be "8`n"
                    @(Get-ChildItem -LiteralPath $TestDrive -Filter '*.tmp' -Force).Count | Should -Be 0
                    { Lock-PurviewPasskeyCounter -KeyFilePath $script:keyFile -SignCount 7 } | Should -Throw
                } finally { $reservation.Lock.Dispose() }
            } finally { $previousReader.Dispose() }

            $next = Lock-PurviewPasskeyCounter -KeyFilePath $script:keyFile -SignCount 2
            try { $next.Count | Should -Be 9 }
            finally { $next.Lock.Dispose() }
        }

        It 'rejects malformed or exhausted value <Value>' -ForEach @(
            @{ Value = '-1' }
            @{ Value = '1.0' }
            @{ Value = '2147483648' }
            @{ Value = '2147483647' }
        ) {
            [IO.File]::WriteAllText($script:counterFile, $Value)
            { Lock-PurviewPasskeyCounter -KeyFilePath $script:keyFile -SignCount 0 } | Should -Throw '*counter*'
            [IO.File]::ReadAllText($script:counterFile) | Should -Be $Value
        }

        It 'rejects linked <Entry> files' -Skip:$IsWindows -ForEach @(
            @{ Entry = 'sidecar' }
            @{ Entry = 'lock' }
        ) {
            $target = $script:keyFile + '.target'
            [IO.File]::WriteAllText($target, '1')
            $link = $script:counterFile
            if ($Entry -eq 'lock') {
                [IO.File]::WriteAllText($script:counterFile, '1')
                $link += '.lock'
            }
            $null = [IO.File]::CreateSymbolicLink($link, $target)
            { Lock-PurviewPasskeyCounter -KeyFilePath $script:keyFile -SignCount 0 } | Should -Throw '*regular file*'
        }

        It 'rejects a sidecar directory before attempting to read it' {
            $null = [IO.Directory]::CreateDirectory($script:counterFile)
            { Lock-PurviewPasskeyCounter -KeyFilePath $script:keyFile -SignCount 0 } | Should -Throw '*regular file*'
        }

        It 'rejects counter directories writable by <Writer>' -Skip:$IsWindows -ForEach @(
            @{ Writer = 'GroupWrite' }
            @{ Writer = 'OtherWrite' }
        ) {
            $directory = [IO.Directory]::CreateDirectory($script:keyFile + '.dir')
            $key = Join-Path $directory.FullName 'key.json'
            [IO.File]::WriteAllText($key, '{}')
            [IO.File]::WriteAllText($key + '.browser-counter', '1')
            [IO.File]::SetUnixFileMode($directory.FullName, [IO.UnixFileMode]'UserRead, UserWrite, UserExecute' -bor [IO.UnixFileMode]$Writer)
            { Lock-PurviewPasskeyCounter -KeyFilePath $key -SignCount 0 } | Should -Throw '*writable by other users*'
        }
    }
}

Describe 'Software passkey sign-in continuation' {
    InModuleScope PurviewInternals {
        BeforeEach {
            $script:keyFile = Join-Path $TestDrive "$([guid]::NewGuid()).json"
            $key = [Security.Cryptography.ECDsa]::Create([Security.Cryptography.ECCurve+NamedCurves]::nistP256)
            try {
                $descriptor = @{
                    username = 'offline@example.test'
                    credentialId = 'AQID'
                    userHandle = 'BAUG'
                    privateKey = $key.ExportPkcs8PrivateKeyPem()
                    signCount = 3
                }
                [IO.File]::WriteAllText($script:keyFile, ($descriptor | ConvertTo-Json))
            }
            finally { $key.Dispose() }
            [IO.File]::WriteAllText($script:keyFile + '.browser-counter', '4')
            Mock Complete-PurviewPortalSignIn { $WebSession }
            Mock Start-Sleep {}
            Mock Invoke-WebRequest { throw 'Unexpected fixture request.' }
            Mock Invoke-WebRequest -ParameterFilter { $Uri -like '*/oauth2/v2.0/authorize?*' } {
                @{
                    StatusCode = 200
                    Content = '{"pgid":"ConvergedSignIn","sErrorCode":"50058","sFT":"flow","sCtx":"ctx","sFidoChallenge":"challenge","oGetCredTypeResult":{"FlowToken":"reload-flow","Credentials":{"HasFido":true,"FidoParams":{"AllowList":["AQID"]}}}}'
                }
            }
            Mock Invoke-WebRequest -ParameterFilter { $Uri -like 'https://login.microsoft.com/common/fido/get?*' } {
                @{
                    StatusCode = 200
                    Content = '{"pgid":"ConvergedSignIn","sCrossDomainCanary":"cross","sessionId":"session","sCtx":"ctx","canary":"canary","sFT":"flow"}'
                }
            }
            Mock Invoke-WebRequest -ParameterFilter { $Uri -eq 'https://login.microsoftonline.com/common/login' } {
                $script:lockHeld = {
                    try {
                        $lock = [IO.File]::Open($script:keyFile + '.browser-counter.lock', 'Open', 'Write', 'None')
                        $lock.Dispose()
                        return $false
                    }
                    catch [System.IO.IOException] {
                        $global:Error.Remove($_)
                        return $true
                    }
                }.InvokeReturnAsIs()
                $script:assertion = $Body.assertion | ConvertFrom-Json
                @{ StatusCode = $script:assertionStatus; Content = $script:assertionPage }
            }
            Mock Invoke-WebRequest -ParameterFilter {
                $Uri -like '*/appverify' -or $Uri -like '*/kmsi' -or $Uri -like '*/resume?*' -or $Uri -like '*login?sso_reload=true'
            } {
                $script:nextUri = ([uri]$Uri).AbsoluteUri
                $script:nextMethod = $Method
                $script:nextBody = $Body
                $WebSession.Cookies.Add([Net.Cookie]::new($script:passkeyCookieName, 'accepted-cookie', '/', 'login.microsoftonline.com'))
                @{ StatusCode = 302; Headers = @{ Location = 'msauth.com.msauth.unsignedapp://auth?code=fixture' } }
            }
            $script:assertionStatus = 200
            $script:passkeyCookieName = 'ESTSAUTH'
        }

        It 'resolves <Page> before checking the <Cookie> cookie' -ForEach @(
            @{ Page = 'CmsiInterrupt'; Path = '/appverify'; Method = 'Post'; Cookie = 'ESTSAUTH' }
            @{ Page = 'KmsiInterrupt'; Path = '/kmsi'; Method = 'Post'; Cookie = 'ESTSAUTHPERSISTENT' }
            @{ Page = 'ConvergedSignIn'; Path = '/common/resume?ctx=old&sessionid=new%20id'; Method = 'Get'; Cookie = 'ESTSAUTHLIGHT' }
            @{ Page = 'Reload'; Path = '/common/login?sso_reload=true'; Method = 'Post'; Cookie = 'ESTSAUTHLIGHT' }
        ) {
            $script:passkeyCookieName = $Cookie
            $pageState = @{ pgid = $Page; canary = 'canary'; sFT = 'flow'; correlationId = 'request'; sCtx = 'ctx' }
            switch ($Page) {
                CmsiInterrupt { $pageState.clientId = '04b07795-8ddb-461a-bbee-02f9e1bf7b46' }
                ConvergedSignIn { $pageState.urlLogin = '/common/resume?ctx=old'; $pageState.sessionId = 'new id' }
                Reload { $pageState = @{} }
            }
            $script:assertionPage = $pageState | ConvertTo-Json -Compress
            $session = Invoke-PurviewPasskeyAuthentication -KeyFilePath $script:keyFile -TenantId '11111111-2222-3333-4444-555555555555'
            Get-PurviewBestEstsCookieValue -Session $session | Should -Be 'accepted-cookie'
            $script:nextUri | Should -Be "https://login.microsoftonline.com$Path"
            [string]$script:nextMethod | Should -Be $Method
            if ($Page -eq 'Reload') { $script:nextBody.flowToken | Should -Be 'reload-flow' }
            $script:lockHeld | Should -BeTrue
            $script:assertion.authenticatorData | Should -Not -BeNullOrEmpty
            [IO.File]::ReadAllText($script:keyFile + '.browser-counter') | Should -Be "5`n"
            Should -Invoke Complete-PurviewPortalSignIn -Times 1 -Exactly -ParameterFilter { $TenantId -eq '11111111-2222-3333-4444-555555555555' }
            $released = [IO.File]::Open($script:keyFile + '.browser-counter.lock', 'Open', 'Write', 'None')
            $released.Dispose()
        }

        It 'redacts an AADSTS error and releases the lock on failed assertion submission' {
            $script:assertionStatus = 400
            $script:assertionPage = '<script>$Config={"sErrorCode":"135017","sErrTxt":"fixture-secret"};</script>'
            { Invoke-PurviewPasskeyAuthentication -KeyFilePath $script:keyFile } | Should -Throw '*AADSTS135017*'
            $script:lockHeld | Should -BeTrue
            $released = [IO.File]::Open($script:keyFile + '.browser-counter.lock', 'Open', 'Write', 'None')
            $released.Dispose()
            ($global:Error | Out-String) | Should -Not -Match 'fixture-secret'
            Should -Invoke Complete-PurviewPortalSignIn -Times 0 -Exactly
        }

        It 'uses Key Vault signing and completes when TenantId is omitted' {
            $keyVaultDescriptor = @{
                username = 'offline@example.test'
                credentialId = 'AQID'
                userHandle = 'BAUG'
                keyVault = @{ vaultName = 'fixture-vault'; keyName = 'fixture-key' }
            }
            [IO.File]::WriteAllText($script:keyFile, ($keyVaultDescriptor | ConvertTo-Json))
            Mock Get-Command -ParameterFilter { $Name -in 'Get-AzAccessToken', 'az' } {}
            Mock Invoke-RestMethod { throw 'Unexpected Key Vault fixture request.' }
            Mock Invoke-RestMethod -ParameterFilter { $Uri -like 'http://169.254.169.254/*' } {
                @{ access_token = 'offline-vault-token' }
            }
            Mock Invoke-RestMethod -ParameterFilter { $Uri -like 'https://fixture-vault.vault.azure.net/keys/fixture-key/sign?*' } {
                @{ value = [Convert]::ToBase64String([byte[]](1..64)) }
            }
            Mock Invoke-WebRequest -ParameterFilter { $Uri -eq 'https://login.microsoftonline.com/common/login' } {
                $WebSession.Cookies.Add([Net.Cookie]::new('ESTSAUTHPERSISTENT', 'accepted-cookie', '/', 'login.microsoftonline.com'))
                @{ StatusCode = 302; Headers = @{ Location = 'msauth.com.msauth.unsignedapp://auth?code=fixture' } }
            }
            $session = Invoke-PurviewPasskeyAuthentication -KeyFilePath $script:keyFile
            Get-PurviewBestEstsCookieValue -Session $session | Should -Be 'accepted-cookie'
            Test-Path -LiteralPath ($script:keyFile + '.browser-counter.lock') | Should -BeFalse
            Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
                $Uri -like 'https://fixture-vault.vault.azure.net/keys/fixture-key/sign?*' -and
                $Headers.Authorization -eq 'Bearer offline-vault-token'
            }
            Should -Invoke Complete-PurviewPortalSignIn -Times 1 -Exactly -ParameterFilter { -not $TenantId }
        }

        It 'rejects conflicting application client IDs' {
            $script:assertionPage = '{"pgid":"CmsiInterrupt","clientId":"11111111-2222-3333-4444-555555555555"}'
            { Invoke-PurviewPasskeyAuthentication -KeyFilePath $script:keyFile } | Should -Throw '*conflicting or invalid client identifier*'
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly -ParameterFilter { $Uri -like '*/appverify' }
        }

        It 'rejects duplicate case-insensitive and nested configuration properties' -ForEach @(
            @{ Config = '{"pgid":"KmsiInterrupt","PGID":"ConvergedSignIn"}' }
            @{ Config = '{"nested":{"flow":"first","flow":"second"}}' }
        ) {
            { Read-PurviewPasskeyAssertionResponse -Response @{ Content = $Config } } | Should -Throw '*ambiguous*'
        }

        It 'chooses only the longest nonempty supported ESTS cookie' {
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $cookies = @{ ESTSAUTH = 'short'; ESTSAUTHPERSISTENT = ''; ESTSAUTHLIGHT = 'longer'; ESTSOTHER = 'much-longer-but-unsupported' }
            foreach ($name in $cookies.Keys) {
                $session.Cookies.Add([Net.Cookie]::new($name, $cookies[$name], '/', 'login.microsoftonline.com'))
            }
            Get-PurviewBestEstsCookieValue -Session $session | Should -Be 'longer'
        }
    }
}
