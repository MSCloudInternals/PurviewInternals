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

        It 'scrubs a transport record that bypasses ErrorVariable and preserves earlier records' {
            try { throw 'unrelated sentinel' } catch { $previous = $global:Error[0] }
            Mock Invoke-WebRequest {
                $record = [System.Management.Automation.ErrorRecord]::new(
                    [InvalidOperationException]::new('underlying-transport-fixture'),
                    'UnderlyingTransportFixture', 'ConnectionError', 'sensitive-target-fixture')
                $global:Error.Insert(0, $record)
                throw 'HTTP 401'
            }
            { Invoke-PurviewRedirectCapturingWebRequest -Uri 'https://login.microsoftonline.com/' -Method Get } | Should -Throw '*HTTP 401*'
            $global:Error.Contains($previous) | Should -BeTrue
            @($global:Error | Where-Object FullyQualifiedErrorId -EQ 'UnderlyingTransportFixture').Count | Should -Be 0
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

        It 'rejects explicit MFA and failure state before reload or cookie handoff' {
            Mock Invoke-WebRequest -ParameterFilter { $Uri -eq 'https://login.microsoftonline.com/common/login' } {
                $WebSession.Cookies.Add([Net.Cookie]::new('ESTSAUTH', 'accepted-cookie', '/', 'login.microsoftonline.com'))
                @{ StatusCode = 200; Content = '{"mfaRequired":true,"Success":false}' }
            }
            { Invoke-PurviewPasskeyAuthentication -KeyFilePath $script:keyFile } | Should -Throw '*still requires an interaction*'
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly -ParameterFilter { $Uri -like '*common/login?sso_reload=true' }
            Should -Invoke Complete-PurviewPortalSignIn -Times 0 -Exactly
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

        It 'rejects failed state with an ESTS cookie after SSO reload' {
            $script:assertionPage = '{}'
            Mock Invoke-WebRequest -ParameterFilter { $Uri -like '*common/login?sso_reload=true' } {
                $WebSession.Cookies.Add([Net.Cookie]::new('ESTSAUTH', 'accepted-cookie', '/', 'login.microsoftonline.com'))
                @{ StatusCode = 200; Content = '{"Success":false}' }
            }
            { Invoke-PurviewPasskeyAuthentication -KeyFilePath $script:keyFile } | Should -Throw '*still requires an interaction*'
            Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -like '*common/login?sso_reload=true' }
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

Describe 'Authentication error records on loopback' {
    It 'scrubs <Transport> <Fault> errors with preference <Preference>' -ForEach @(
        @{ Transport = 'Web'; Fault = '401'; Preference = 'Continue' }
        @{ Transport = 'Web'; Fault = '401'; Preference = 'Stop' }
        @{ Transport = 'Rest'; Fault = '401'; Preference = 'Continue' }
        @{ Transport = 'Rest'; Fault = '401'; Preference = 'Stop' }
        @{ Transport = 'Rest'; Fault = '503'; Preference = 'Stop' }
        @{ Transport = 'Web'; Fault = 'Refused'; Preference = 'Continue' }
        @{ Transport = 'Web'; Fault = 'Refused'; Preference = 'Stop' }
        @{ Transport = 'Rest'; Fault = 'Refused'; Preference = 'Continue' }
        @{ Transport = 'Rest'; Fault = 'Refused'; Preference = 'Stop' }
    ) {
        $request = {
            param($Manifest, $Port, $Transport, $Preference)
            Import-Module $Manifest -ErrorAction Stop
            & (Get-Module PurviewInternals) {
                param($Port, $Transport, $Preference)
                $ErrorActionPreference = $Preference
                try { throw 'preserved unrelated error' } catch { $previous = $global:Error[0] }
                $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                try {
                    $session.Proxy = [Net.WebProxy]::new()
                    $execute = {
                        [CmdletBinding()]
                        param([string]$Uri, $Session, [switch]$Rest)
                        $headers = @{ Authorization = 'Bearer fixture-authorization-marker' }
                        if (-not $Rest) {
                            Invoke-PurviewRedirectCapturingWebRequest -Uri $uri -Method Get -Session $session -Headers $headers
                        }
                        else { Invoke-PurviewAuthRestMethod -Uri $uri -WebSession $session -Headers $headers }
                    }
                    $failure = $null
                    $captured = @()
                    try {
                        & $execute -Uri "http://127.0.0.1:$Port/fixture-uri-marker" -Session $session -Rest:($Transport -eq 'Rest') -ErrorVariable captured
                    }
                    catch { $failure = $_.Exception.Message }
                    $records = @($global:Error.ToArray() + @($captured | ForEach-Object { $_ }) | ForEach-Object {
                        if ($_ -is [System.Management.Automation.RuntimeException]) { $_.ErrorRecord }
                        else { $_ }
                    })
                    $inspection = foreach ($record in $records) {
                        if (-not $record) { continue }
                        if ($record.Exception) { $record.Exception.ToString() }
                        $record.ErrorDetails.Message
                        $record.TargetObject | Out-String
                        $response = $record.Exception.Response
                        $response.Headers | Out-String
                        $response.RequestMessage.Headers | Out-String
                        $record.TargetObject.Headers | Out-String
                        $record.TargetObject.RequestUri
                    }
                    @{
                        Failure = $failure
                        Exposed = ($inspection | Out-String)
                        PreviousRetained = $global:Error.Contains($previous)
                        Underlying = @($records | Where-Object { $_ -and $_.Exception.Message -notmatch '^(Authentication web request failed|preserved unrelated error)' }).Count
                    }
                }
                finally { $session.Dispose() }
            } $Port $Transport $Preference
        }

        $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
        $runner = [powershell]::Create()
        try {
            $listener.Start()
            $port = $listener.LocalEndpoint.Port
            if ($Fault -eq 'Refused') { $listener.Stop() }
            $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
            $null = $runner.AddScript($request.ToString()).AddArgument($manifest).AddArgument($port).AddArgument($Transport).AddArgument($Preference)
            $operation = $runner.BeginInvoke()
            $timeout = [TimeSpan]::FromSeconds(10)
            if ($Fault -ne 'Refused') {
                $client = $listener.AcceptTcpClientAsync().WaitAsync($timeout).GetAwaiter().GetResult()
                try {
                    $stream = $client.GetStream()
                    $stream.ReadTimeout = 5000
                    $reader = [IO.StreamReader]::new($stream, [Text.Encoding]::ASCII)
                    $headers = while ($line = $reader.ReadLine()) { $line }
                    $headers | Should -Contain 'Authorization: Bearer fixture-authorization-marker'
                    $body = '{"error":"fixture-body-marker"}'
                    $statusLine = if ($Fault -eq '401') { '401 Unauthorized' } else { '503 Service Unavailable' }
                    $reply = "HTTP/1.1 $statusLine`r`nSet-Cookie: fixture=fixture-cookie-marker; Path=/`r`nContent-Type: application/json`r`nContent-Length: $($body.Length)`r`nConnection: close`r`n`r`n$body"
                    $bytes = [Text.Encoding]::ASCII.GetBytes($reply)
                    $stream.Write($bytes, 0, $bytes.Length)
                }
                finally { $client.Dispose() }
            }
            $operation.AsyncWaitHandle.WaitOne($timeout) | Should -BeTrue
            $result = $runner.EndInvoke($operation) | Where-Object { $_ -is [hashtable] } | Select-Object -Last 1
            $runner.Streams.Error.Count | Should -Be 0
            $result.Failure | Should -Match '^Authentication web request failed'
            if ($Fault -ne 'Refused') { $result.Failure | Should -Match "HTTP $Fault" }
            $result.PreviousRetained | Should -BeTrue
            $result.Underlying | Should -Be 0
            $result.Exposed | Should -Not -Match 'fixture-(uri|authorization|cookie|body)-marker'
        }
        finally {
            $listener.Stop()
            $runner.Dispose()
        }
    }
}

Describe 'Authentication review regressions' {
    InModuleScope PurviewInternals {
        It 'honors otpauth digits and period and allows explicit overrides' {
            $uri = 'otpauth://totp/fixture?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ&digits=8&period=60'
            $timestamp = [DateTimeOffset]::FromUnixTimeSeconds(59)
            Get-PurviewTotpCode -Secret $uri -Timestamp $timestamp | Should -Be '84755224'
            Get-PurviewTotpCode -Secret $uri -Timestamp $timestamp -Digits 6 -Period 30 | Should -Be '287082'
        }

        It 'rejects invalid otpauth option <Query>' -ForEach @(
            @{ Query = 'digits=7'; Name = 'digits' }
            @{ Query = 'digits=8&digits=6'; Name = 'digits' }
            @{ Query = 'period=0'; Name = 'period' }
            @{ Query = 'period=-1'; Name = 'period' }
            @{ Query = 'period=NaN'; Name = 'period' }
        ) {
            { Get-PurviewTotpCode -Secret "otpauth://totp/fixture?secret=JBSWY3DPEHPK3PXP&$Query" } | Should -Throw "*$Name*"
        }

        It 'preserves auth state for <Fixture> on <Flow>' -ForEach @(
            foreach ($flow in 'Passkey', 'Credential', 'Phone') {
                @{ Flow = $flow; Fixture = 'Keys' }
                @{ Flow = $flow; Fixture = 'Config marker' }
            }
        ) {
            $script:authJson = if ($Fixture -eq 'Keys') {
                '{"pgid":"ConvergedTFA","Keys":"foo","sErrorCode":"50126"}'
            } else { '{"pgid":"ConvergedTFA","text":"$Config={}"}' }
            $expected = if ($Fixture -eq 'Keys') { '*50126*' } else { '*interaction*' }

            if ($Flow -eq 'Passkey') {
                { Assert-PurviewAuthenticationComplete -AuthState (Read-PurviewPasskeyAssertionResponse @{ Content = $script:authJson }) } |
                    Should -Throw $expected
            }
            else {
                # Exercise the common resolver as used by password submission and phone approval.
                $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                try {
                    $outcome = Resolve-PurviewAuthenticationResponse -Response @{ StatusCode = 200; Content = $script:authJson } -Session $session
                    $outcome.AuthState.pgid | Should -Be 'ConvergedTFA'
                    if ($Flow -eq 'Credential') {
                        Mock Get-PurviewPortalLoginState { @{ Config = @{ urlPost = '/common/login' } } }
                        Mock Invoke-WebRequest { @{ StatusCode = 200; Content = $script:authJson } }
                        Mock Get-PurviewSupportedMfaOption { throw 'MFA interaction is required' }
                        $password = [Net.NetworkCredential]::new('', 'fixture').SecurePassword
                        { Invoke-PurviewCredentialAuthentication -Username 'offline@example.test' -Password $password } | Should -Throw $expected
                    }
                    else {
                        Mock Get-PurviewPortalLoginState { @{ Config = @{ pgid = 'ConvergedTFA' } } }
                        Mock Test-PurviewPhoneSignInSasReady { $true }
                        Mock Invoke-PurviewPhoneSignInSasAuthentication {
                            $Session.Cookies.Add([Net.Cookie]::new('ESTSAUTH', 'fixture', '/', 'login.microsoftonline.com'))
                            @{ Outcome = (Resolve-PurviewAuthenticationResponse -Response @{ StatusCode = 200; Content = $script:authJson } -Session $Session) }
                        }
                        { Invoke-PurviewPhoneSignInAuthentication -Username 'offline@example.test' } | Should -Throw $expected
                    }
                }
                finally { $session.Dispose() }
            }
        }

        It 'rejects duplicate properties in standalone credential and phone authentication JSON' {
            { Get-PurviewAuthStateFromResponse @{ Content = '{"pgid":"ConvergedTFA","PGID":"done","text":"$Config={}"}' } } |
                Should -Throw '*ambiguous*'
        }

        It 'rejects credential HTTP <Status> with an ESTS cookie' -ForEach @(
            @{ Status = 503; Json = '{}' }
            @{ Status = 401; Json = '{"message":"failed"}' }
        ) {
            $script:failedStatus = $Status
            $script:failedJson = $Json
            Mock Get-PurviewPortalLoginState { @{ Config = @{ urlPost = '/common/login' } } }
            Mock Invoke-WebRequest {
                $WebSession.Cookies.Add([Net.Cookie]::new('ESTSAUTH', 'fixture', '/', 'login.microsoftonline.com'))
                @{ StatusCode = $script:failedStatus; Content = $script:failedJson }
            }
            $password = [Net.NetworkCredential]::new('', 'fixture').SecurePassword
            { Invoke-PurviewCredentialAuthentication -Username 'offline@example.test' -Password $password } | Should -Throw "*HTTP $Status*"
        }

        It 'rejects SAS ProcessAuth HTTP 500 even with an ESTS cookie' {
            Mock Invoke-WebRequest {
                $WebSession.Cookies.Add([Net.Cookie]::new('ESTSAUTH', 'fixture', '/', 'login.microsoftonline.com'))
                @{ StatusCode = 500; Content = '{}' }
            }
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            try {
                { Invoke-PurviewSasProcessAuth -SelectedMethod PhoneAppOTP -Username 'offline@example.test' -BeginAuth @{ Ctx = 'fixture' } -AuthState @{ sCtx = 'fixture' } -Session $session -Headers @{} -ProcessAuthUri 'https://login.microsoftonline.com/common/SAS/ProcessAuth' } |
                    Should -Throw '*HTTP 500*'
            }
            finally { $session.Dispose() }
        }

        It 'redacts malformed Browser cookie conversion on the <Source> path without retaining the value' -ForEach @(
            @{ Source = 'Jar' }
            @{ Source = 'Fallback' }
        ) {
            $failure = $null
            $recorded = @()
            try {
                if ($Source -eq 'Jar') {
                    Connect-PurviewAuthArtifactSet -EstsAuthCookieValue 'fixture' -Cookies @(@{ name = 'ESTSAUTH'; value = 'cookie-review,secret-marker'; domain = 'login.microsoftonline.com'; path = '/' }) -ErrorVariable recorded
                }
                else {
                    Connect-PurviewAuthArtifactSet -EstsAuthCookieValue 'cookie-review,secret-marker' -ErrorVariable recorded
                }
            }
            catch { $failure = $_.Exception.Message }
            $failure | Should -Be 'Purview could not import an authentication cookie.'
            $details = @($global:Error.ToArray() + @($recorded | ForEach-Object { $_ }) | ForEach-Object {
                $errorRecord = if ($_ -is [System.Management.Automation.RuntimeException]) { $_.ErrorRecord } else { $_ }
                if ($errorRecord.Exception) { $errorRecord.Exception.ToString() }
                $errorRecord.ErrorDetails.Message
                $errorRecord.TargetObject
            })
            ($details | Out-String) | Should -Not -Match 'cookie-review,secret-marker'
        }
    }
}

Describe 'Purview callback review regressions' {
    InModuleScope PurviewInternals {
        BeforeEach {
            $script:callbackForm = '<form method="post" action="https://purview.microsoft.com/"><input type="hidden" name="code" value="c1"><input type="hidden" name="id_token" value="t1"><input type="hidden" name="state" value="s1"><input type="hidden" name="session_state" value="ss1"></form>'
            Mock Invoke-WebRequest { throw 'Unexpected offline request.' }
            Mock Invoke-WebRequest -ParameterFilter { "$Uri" -eq 'https://purview.microsoft.com/' -and $Method -eq 'Get' } {
                @{ StatusCode = 302; Headers = @{ Location = 'https://login.microsoftonline.com/common/oauth2/authorize?client_id=80ccca67-54bd-44ab-8625-4b79c4dc7775' } }
            }
        }

        It 'rejects hidden callback fields returned with HTTP 503' {
            Mock Invoke-WebRequest -ParameterFilter { "$Uri" -like 'https://login.microsoftonline.com/common/oauth2/authorize*' } {
                @{ StatusCode = 503; Content = $script:callbackForm }
            }
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            try {
                { Complete-PurviewPortalSignIn -WebSession $session } | Should -Throw '*HTTP 503*'
                Should -Invoke Invoke-WebRequest -Times 0 -Exactly -ParameterFilter { "$Uri" -eq 'https://purview.microsoft.com/' -and $Method -eq 'Post' }
            }
            finally { $session.Dispose() }
        }

        It 'refuses a second CmsiInterrupt after an intervening KmsiInterrupt' {
            Mock Invoke-WebRequest -ParameterFilter { "$Uri" -like 'https://login.microsoftonline.com/common/oauth2/authorize*' -or "$Uri" -like '*/kmsi' } {
                @{ StatusCode = 200; Content = '<script>$Config={"pgid":"CmsiInterrupt","canary":"fixture","sFT":"flow","sCtx":"ctx"};</script>' }
            }
            Mock Invoke-WebRequest -ParameterFilter { "$Uri" -like '*/appverify' } {
                @{ StatusCode = 200; Content = '<script>$Config={"pgid":"KmsiInterrupt","canary":"fixture","sFT":"flow","sCtx":"ctx"};</script>' }
            }
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            try {
                { Complete-PurviewPortalSignIn -WebSession $session } | Should -Throw '*repeated the application confirmation*'
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { "$Uri" -like '*/appverify' }
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { "$Uri" -like '*/kmsi' }
                Should -Invoke Invoke-WebRequest -Times 0 -Exactly -ParameterFilter { "$Uri" -eq 'https://purview.microsoft.com/' -and $Method -eq 'Post' }
            }
            finally { $session.Dispose() }
        }

        It 'posts a complete TAP form to the trusted Purview callback' {
            Mock Get-PurviewPortalLoginState { @{ Config = @{ urlPost = '/common/login' } } }
            Mock Invoke-WebRequest -ParameterFilter { "$Uri" -eq 'https://login.microsoftonline.com/common/login' } {
                $WebSession.Cookies.Add([Net.Cookie]::new('ESTSAUTH', 'fixture', '/', 'login.microsoftonline.com'))
                @{ StatusCode = 200; Content = $script:callbackForm }
            }
            Mock Invoke-WebRequest -ParameterFilter { "$Uri" -eq 'https://purview.microsoft.com/' -and $Method -eq 'Post' } {
                $WebSession.Cookies.Add([Net.Cookie]::new('sccauth', 'portal-fixture', '/', 'purview.microsoft.com'))
                @{ StatusCode = 302; Headers = @{ Location = '/' } }
            }
            $tap = [Net.NetworkCredential]::new('', 'fixture').SecurePassword
            $result = Invoke-PurviewTemporaryAccessPassAuthentication -Username 'offline@example.test' -TemporaryAccessPass $tap -TenantId '11111111-2222-3333-4444-555555555555'
            $result.EstsAuthCookieValue | Should -Be 'fixture'
            $result.WebSession.Cookies.GetCookies('https://purview.microsoft.com/')['sccauth'].Value | Should -Be 'portal-fixture'
            Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
                "$Uri" -eq 'https://purview.microsoft.com/' -and $Method -eq 'Post' -and $Body -match 'id_token=t1'
            }
        }

        It 'rejects <Destination> as TAP completion even if a cookie exists' -ForEach @(
            @{ Destination = 'https://other.invalid/?code=foo' }
            @{ Destination = 'https://purview.microsoft.com:444/?code=foo' }
            @{ Destination = 'https://user@purview.microsoft.com/?code=foo' }
            @{ Destination = 'https://purview.microsoft.com/other?code=foo' }
        ) {
            $script:destination = $Destination
            Mock Get-PurviewPortalLoginState { @{ Config = @{ urlPost = '/common/login' } } }
            Mock Invoke-WebRequest -ParameterFilter { "$Uri" -eq 'https://login.microsoftonline.com/common/login' } {
                $WebSession.Cookies.Add([Net.Cookie]::new('ESTSAUTH', 'fixture', '/', 'login.microsoftonline.com'))
                @{ StatusCode = 302; Headers = @{ Location = $script:destination } }
            }
            $tap = [Net.NetworkCredential]::new('', 'fixture').SecurePassword
            { Invoke-PurviewTemporaryAccessPassAuthentication -Username 'offline@example.test' -TemporaryAccessPass $tap -TenantId '11111111-2222-3333-4444-555555555555' } |
                Should -Throw '*unexpected callback destination*'
            Should -Invoke Invoke-WebRequest -Times 1 -Exactly
        }
    }
}

Describe 'Terminal Purview callback validation' {
    InModuleScope PurviewInternals {
        BeforeEach {
            $script:roundTwoForm = '<form action="https://purview.microsoft.com/"><input type="hidden" name="code" value="c1"><input type="hidden" name="id_token" value="t1"><input type="hidden" name="state" value="s1"><input type="hidden" name="session_state" value="ss1"></form>'
            $script:roundTwoBootstrapPage = $script:roundTwoForm
            $script:roundTwoCallback = @{ StatusCode = 200; Content = '' }
            $script:roundTwoSetEsts = $true
            $script:roundTwoSetScc = $true
            Mock Get-PurviewPortalLoginState { @{ Config = @{ urlPost = '/common/login' } } }
            Mock Invoke-WebRequest { throw 'Unexpected offline request.' }
            Mock Invoke-WebRequest -ParameterFilter { "$Uri" -eq 'https://login.microsoftonline.com/common/login' } {
                if ($script:roundTwoSetEsts) {
                    $WebSession.Cookies.Add([Net.Cookie]::new('ESTSAUTH', 'offline-fixture', '/', 'login.microsoftonline.com'))
                }
                @{ StatusCode = 200; Content = $script:roundTwoBootstrapPage }
            }
            Mock Invoke-WebRequest -ParameterFilter { "$Uri" -eq 'https://purview.microsoft.com/' -and $Method -eq 'Get' } {
                @{ StatusCode = 200; Content = $script:roundTwoBootstrapPage }
            }
            Mock Invoke-WebRequest -ParameterFilter { "$Uri" -eq 'https://purview.microsoft.com/' -and $Method -eq 'Post' } {
                if ($script:roundTwoSetScc) {
                    $WebSession.Cookies.Add([Net.Cookie]::new('sccauth', 'portal-fixture', '/', 'purview.microsoft.com'))
                }
                $script:roundTwoCallback
            }
        }

        It 'rejects <Case> on <Flow> despite a completion cookie' -ForEach @(
            foreach ($flow in 'TAP', 'Portal') {
                @{ Flow = $flow; Case = 'pending JSON'; Status = 200; Content = '{"pgid":"ConvergedTFA"}'; Expected = '*requires an interaction*' }
                @{ Flow = $flow; Case = 'denied JSON'; Status = 200; Content = '{"error":"access_denied"}'; Expected = '*Entra authentication failed*' }
                @{ Flow = $flow; Case = 'denied Config'; Status = 200; Content = '<script>$Config={"sErrorCode":"50126"};</script>'; Expected = '*50126*' }
                @{ Flow = $flow; Case = 'redirect error query'; Status = 302; Location = '/?error=access_denied'; Expected = '*reported an authentication error*' }
                @{ Flow = $flow; Case = 'redirect error description'; Status = 303; Location = '/?error_description='; Expected = '*reported an authentication error*' }
                @{ Flow = $flow; Case = 'foreign redirect'; Status = 302; Location = 'https://other.invalid/'; Expected = '*unexpected destination*' }
                @{ Flow = $flow; Case = 'HTTP 307 to a foreign host'; Status = 307; Location = 'https://other.invalid/'; Expected = '*POST-preserving redirect*' }
                @{ Flow = $flow; Case = 'HTTP 308 to a foreign host'; Status = 308; Location = 'https://other.invalid/'; Expected = '*POST-preserving redirect*' }
            }
        ) {
            $script:roundTwoCallback = @{ StatusCode = $Status; Content = $Content; Headers = @{ Location = $Location } }
            if ($Flow -eq 'TAP') {
                $tap = [Net.NetworkCredential]::new('', 'fixture').SecurePassword
                { Invoke-PurviewTemporaryAccessPassAuthentication -Username 'offline@example.test' -TemporaryAccessPass $tap -TenantId 'fixture' } |
                    Should -Throw $Expected
            }
            else {
                $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                try { { Complete-PurviewPortalSignIn -WebSession $session } | Should -Throw $Expected }
                finally { $session.Dispose() }
            }
            Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { "$Uri" -eq 'https://purview.microsoft.com/' -and $Method -eq 'Post' }
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly -ParameterFilter { "$Uri" -like '*other.invalid*' }
        }

        It 'requires a valid cookie after a successful TAP callback' {
            $script:roundTwoSetEsts = $false
            $script:roundTwoSetScc = $false
            $tap = [Net.NetworkCredential]::new('', 'fixture').SecurePassword
            { Invoke-PurviewTemporaryAccessPassAuthentication -Username 'offline@example.test' -TemporaryAccessPass $tap -TenantId 'fixture' } |
                Should -Throw '*No supported authentication cookie*'
        }

        It 'retains the Entra artifact after a validated same-origin TAP redirect' {
            $script:roundTwoSetScc = $false
            $script:roundTwoCallback = @{ StatusCode = 302; Headers = @{ Location = '/home?tab=fixture' } }
            $tap = [Net.NetworkCredential]::new('', 'fixture').SecurePassword
            $auth = Invoke-PurviewTemporaryAccessPassAuthentication -Username 'offline@example.test' -TemporaryAccessPass $tap -TenantId 'fixture'
            try { $auth.EstsAuthCookieValue | Should -Be 'offline-fixture' }
            finally { $auth.WebSession.Dispose() }
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly -ParameterFilter { "$Uri" -like 'https://purview.microsoft.com/home*' }
        }

        It 'returns the verified TAP portal session when only sccauth is set' {
            $script:roundTwoSetEsts = $false
            $tap = [Net.NetworkCredential]::new('', 'fixture').SecurePassword
            $auth = Invoke-PurviewTemporaryAccessPassAuthentication -Username 'offline@example.test' -TemporaryAccessPass $tap -TenantId 'fixture'
            try {
                $auth.EstsAuthCookieValue | Should -BeNullOrEmpty
                $auth.WebSession.Cookies.GetCookies('https://purview.microsoft.com/')['sccauth'].Value | Should -Be 'portal-fixture'
            }
            finally { $auth.WebSession.Dispose() }
        }

        It 'rejects <Case> in direct bootstrap before posting its hidden fields' -ForEach @(
            @{ Case = 'a pending page'; Config = '<script>$Config={"pgid":"ConvergedTFA"};</script>'; Expected = '*requires an interaction*' }
            @{ Case = 'explicit MFA'; Config = '<script>$Config={"mfaRequired":true};</script>'; Expected = '*requires an interaction*' }
            @{ Case = 'unsuccessful state'; Config = '<script>$Config={"Success":false};</script>'; Expected = '*requires an interaction*' }
            @{ Case = 'a denial'; Config = '<script>$Config={"sErrorCode":"50126"};</script>'; Expected = '*50126*' }
            @{ Case = 'a foreign action'; Action = 'https://other.invalid/'; Expected = '*unexpected Purview callback destination*' }
        ) {
            $script:roundTwoBootstrapPage = $script:roundTwoForm + $Config
            if ($Action) { $script:roundTwoBootstrapPage = $script:roundTwoForm.Replace('https://purview.microsoft.com/', $Action) }
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            try { { Complete-PurviewPortalSignIn -WebSession $session } | Should -Throw $Expected }
            finally { $session.Dispose() }
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly -ParameterFilter { $Method -eq 'Post' }
        }

        It 'rejects split and ambiguous callback forms before TAP submits a portal request' -ForEach @(
            @{ Case = 'split'; Expected = '*incomplete Purview callback form*' }
            @{ Case = 'ambiguous'; Expected = '*ambiguous Purview callback forms*' }
        ) {
            if ($Case -eq 'split') {
                $script:roundTwoBootstrapPage = $script:roundTwoForm.Replace('<input type="hidden" name="id_token"', '</form><form action="https://other.invalid/"><input type="hidden" name="id_token"')
            }
            else { $script:roundTwoBootstrapPage = $script:roundTwoForm + $script:roundTwoForm }
            $tap = [Net.NetworkCredential]::new('', 'fixture').SecurePassword
            { Invoke-PurviewTemporaryAccessPassAuthentication -Username 'offline@example.test' -TemporaryAccessPass $tap -TenantId 'fixture' } |
                Should -Throw $Expected
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly -ParameterFilter { "$Uri" -like 'https://purview.microsoft.com/*' -or "$Uri" -like '*other.invalid*' }
        }

        It 'ignores markup in comments and quoted attributes while collecting callback fields' {
            $script:roundTwoBootstrapPage = @'
<form action="https://purview.microsoft.com/">
<input type="hidden" name="code" value="c1">
<!-- <input type="hidden" name="id_token" value="comment"> -->
<div title='<input type="hidden" name="state" value="attribute">'></div>
<input type="hidden" name="session_state" value="ss1">
</form>
'@
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            try { { Complete-PurviewPortalSignIn -WebSession $session } | Should -Throw '*incomplete Purview callback form*' }
            finally { $session.Dispose() }
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly -ParameterFilter { $Method -eq 'Post' }
        }

        It 'decodes and encodes single-quoted TAP form attributes' {
            $script:roundTwoBootstrapPage = @'
<form action='https:&#47;&#47;purview.microsoft.com&#47;'>
<input value='abc&#43;d&#61;' type='hidden' name='c&#111;de'>
<input name='id_token' value='fixture' type='hidden'>
<input name='state' type='hidden' value='state'>
<input type='hidden' name='session_state' value='session'>
</form>
'@
            $tap = [Net.NetworkCredential]::new('', 'fixture').SecurePassword
            $auth = Invoke-PurviewTemporaryAccessPassAuthentication -Username 'offline@example.test' -TemporaryAccessPass $tap -TenantId 'fixture'
            $auth.WebSession.Dispose()
            Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
                "$Uri" -eq 'https://purview.microsoft.com/' -and $Method -eq 'Post' -and $Body -cmatch '(?:^|&)code=abc%2Bd%3D(?:&|$)'
            }
        }
    }
}
