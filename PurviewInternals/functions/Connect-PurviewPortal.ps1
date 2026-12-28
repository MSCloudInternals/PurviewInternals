function Connect-PurviewPortal {
    <#
    .SYNOPSIS
    Connects the current PowerShell process to the Microsoft Purview portal.

    .DESCRIPTION
    Establishes a reusable session for purview.microsoft.com by accepting existing
    portal or ESTS authentication artifacts or by running one of the built-in
    Entra sign-in flows.

    The default Browser parameter set opens a visible browser with a dedicated
    Chromium profile. A later invocation with the same browser and profile can
    reuse that profile's sign-in state. Supported connection paths include:
      - interactive browser sign-in (default, or -Browser / -BrowserSignIn)
      - browser-managed SSO (-SSO, optionally with -Visible or -TenantId)
      - validated session reset (-ResetWebSession)
      - manual portal cookies (-SccAuth and optional -Xsrf)
      - existing WebRequestSession (-WebSession)
      - ESTS authentication cookie (-EstsAuthCookieValue / -SecureEstsAuthCookieValue)
      - username/password with optional MFA (-Credential or -Username / -Password)
      - Temporary Access Pass (-TemporaryAccessPass / -TAP)
      - Microsoft Authenticator phone sign-in (-PhoneSignIn)
      - local or Azure Key Vault-backed software passkey (-KeyFilePath)

    If browser sign-in offers a passkey, select and approve it through the normal browser
    or operating system prompt. Broker SSO requires a supported Purview transport
    outside this command.

    .PARAMETER SccAuth
    Uses an existing sccauth value supplied by the caller in the Manual parameter set.

    .PARAMETER Xsrf
    Optional XSRF-TOKEN cookie value supplied with -SccAuth in the Manual parameter set.
    When provided, skips the initial portal priming GET request.

    .PARAMETER WebSession
    Uses an existing WebRequestSession in the WebSession parameter set.
    Reconnect priming and validation require an independent cookie container.

    .PARAMETER EstsAuthCookieValue
    The ESTSAUTHPERSISTENT cookie value from login.microsoftonline.com as plain text.

    .PARAMETER SecureEstsAuthCookieValue
    The ESTSAUTHPERSISTENT cookie value from login.microsoftonline.com as a SecureString.

    .PARAMETER Credential
    A PSCredential object containing the username and password for Entra web sign-in.

    .PARAMETER Password
    The password SecureString for the explicit credential parameter set. Pair with -Username.

    .PARAMETER TotpSecret
    Optional Base32-encoded TOTP secret used to complete Authenticator OTP challenges during credential sign-in.

    .PARAMETER MfaMethod
    Preferred MFA method for credential sign-in: PhoneAppOTP, PhoneAppNotification, or OneWaySMS.

    .PARAMETER TemporaryAccessPass
    The Temporary Access Pass SecureString for Entra sign-in. Alias: TAP.

    .PARAMETER PhoneSignIn
    Uses Microsoft Authenticator passwordless phone sign-in.

    .PARAMETER KeyFilePath
    Path to a software passkey JSON file (local private key or Azure Key Vault-backed) for native Entra FIDO sign-in.

    .PARAMETER KeyVaultTenantId
    Optional Entra tenant ID used when acquiring a Key Vault access token for Key Vault-backed passkeys.

    .PARAMETER KeyVaultClientId
    Optional client ID of a user-assigned managed identity used when acquiring a Key Vault access token from IMDS.

    .PARAMETER KeyVaultApiVersion
    Azure Key Vault REST API version used for Sign operations. Defaults to 7.4.

    .PARAMETER Browser
    Explicitly selects the interactive Chromium browser sign-in flow. Alias: BrowserSignIn.

    .PARAMETER SSO
    Uses browser-managed sign-in with a dedicated SSO profile. Headless sign-in
    reuses a signed-in profile or supported Windows browser SSO. Use -Visible
    to complete interactive sign-in. The candidate session's Graph organization
    identifies the tenant before publication.

    .PARAMETER Visible
    Opens the SSO browser window to complete any sign-in prompts.

    .PARAMETER ResetWebSession
    Validates a new web session from the active portal session and releases
    retained browser profile access on success. Verify identity again afterward.

    .PARAMETER BrowserPath
    Selects a trusted Chromium browser executable or launcher. Windows and Linux
    have automatic discovery. Use an explicit executable path on macOS.

    .PARAMETER ProfilePath
    Selects a dedicated persistent browser profile directory.

    .PARAMETER PrivateSession
    Uses a temporary browser profile and takes precedence over ProfilePath.

    .PARAMETER Username
    Supplies a browser sign-in hint, or the sign-in username for credential,
    Temporary Access Pass, and phone sign-in flows.

    .PARAMETER TenantId
    For SSO, optionally selects a nonempty GUID. The Graph organization must
    match that GUID. With no tenant specified, SSO derives it from Graph.
    Other connection modes use this as an optional tenant routing selector.

    .PARAMETER TimeoutSeconds
    Sets the timeout budget for browser startup and sign-in, credential MFA,
    or phone sign-in. SSO defaults to 30 seconds headless or 180 seconds visible.

    .PARAMETER SkipValidation
    Skips the optional portal validation probes. Ordinary session setup can still
    occur. Use Get-PurviewConnection -Status to view the module's local state.

    .PARAMETER ResetProfile
    Compatibility switch that stops execution before accessing any profile.
    Use PrivateSession or choose a new dedicated ProfilePath for a fresh sign-in.

    .PARAMETER ClientVersion
    Overrides the portal client version used by the connection.

    .PARAMETER UserAgent
    Overrides the user agent used for supported browser and portal requests.

    .EXAMPLE
    Connect-PurviewPortal -ProfilePath (Join-Path $HOME 'PurviewBrowserProfile')

    Connects using a dedicated browser profile.

    .EXAMPLE
    Connect-PurviewPortal -PrivateSession

    Connects using a temporary private browser profile.

    .EXAMPLE
    Connect-PurviewPortal -KeyFilePath '.\admin.passkey.json'

    Connects using a local or Azure Key Vault-backed software passkey.

    .EXAMPLE
    Connect-PurviewPortal -Username 'admin@contoso.com' -PhoneSignIn

    Connects using Microsoft Authenticator passwordless phone sign-in.

    .LINK
    Get-PurviewConnection

    .LINK
    Disconnect-PurviewPortal
    #>
    [CmdletBinding(DefaultParameterSetName = 'Browser')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Manual')]
        $SccAuth,

        [Parameter(ParameterSetName = 'Manual')]
        $Xsrf,

        [Parameter(Mandatory, ParameterSetName = 'WebSession')]
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [Parameter(Mandatory, ParameterSetName = 'EstsPlainText', ValueFromPipeline)]
        [string]$EstsAuthCookieValue,

        [Parameter(Mandatory, ParameterSetName = 'EstsSecureString', ValueFromPipeline)]
        [System.Security.SecureString]$SecureEstsAuthCookieValue,

        [Parameter(Mandatory, ParameterSetName = 'Credential')]
        [PSCredential]$Credential,

        [Parameter(Mandatory, ParameterSetName = 'CredentialExplicit')]
        [SecureString]$Password,

        [Parameter(ParameterSetName = 'Credential')]
        [Parameter(ParameterSetName = 'CredentialExplicit')]
        [string]$TotpSecret,

        [Parameter(ParameterSetName = 'Credential')]
        [Parameter(ParameterSetName = 'CredentialExplicit')]
        [ValidateSet('PhoneAppOTP', 'PhoneAppNotification', 'OneWaySMS')]
        [string]$MfaMethod,

        [Parameter(Mandatory, ParameterSetName = 'TemporaryAccessPass')]
        [Alias('TAP')]
        [SecureString]$TemporaryAccessPass,

        [Parameter(Mandatory, ParameterSetName = 'PhoneSignIn')]
        [switch]$PhoneSignIn,

        [Parameter(Mandatory, ParameterSetName = 'SoftwarePasskey')]
        [string]$KeyFilePath,

        [Parameter(ParameterSetName = 'SoftwarePasskey')]
        [string]$KeyVaultTenantId,

        [Parameter(ParameterSetName = 'SoftwarePasskey')]
        [string]$KeyVaultClientId,

        [Parameter(ParameterSetName = 'SoftwarePasskey')]
        [string]$KeyVaultApiVersion = '7.4',

        [Parameter(ParameterSetName = 'Browser')]
        [Alias('BrowserSignIn')]
        [switch]$Browser,

        [Parameter(ParameterSetName = 'SSO')]
        [Parameter(ParameterSetName = 'Browser')]
        [Parameter(ParameterSetName = 'Manual')]
        [Parameter(ParameterSetName = 'WebSession')]
        [Parameter(ParameterSetName = 'EstsPlainText')]
        [Parameter(ParameterSetName = 'EstsSecureString')]
        [Parameter(ParameterSetName = 'Credential')]
        [Parameter(ParameterSetName = 'CredentialExplicit')]
        [Parameter(ParameterSetName = 'TemporaryAccessPass')]
        [Parameter(ParameterSetName = 'PhoneSignIn')]
        [Parameter(ParameterSetName = 'SoftwarePasskey')]
        [string]$TenantId,

        [Parameter(ParameterSetName = 'Browser')]
        [Parameter(ParameterSetName = 'Manual')]
        [Parameter(ParameterSetName = 'WebSession')]
        [Parameter(ParameterSetName = 'EstsPlainText')]
        [Parameter(ParameterSetName = 'EstsSecureString')]
        [Parameter(ParameterSetName = 'Credential')]
        [Parameter(ParameterSetName = 'CredentialExplicit')]
        [Parameter(ParameterSetName = 'TemporaryAccessPass')]
        [Parameter(ParameterSetName = 'PhoneSignIn')]
        [Parameter(ParameterSetName = 'SoftwarePasskey')]
        [string]$ClientVersion,

        [Parameter(ParameterSetName = 'Browser')]
        [Parameter(ParameterSetName = 'CredentialExplicit')]
        [Parameter(ParameterSetName = 'TemporaryAccessPass')]
        [Parameter(ParameterSetName = 'PhoneSignIn')]
        [string]$Username,

        [Parameter(ParameterSetName = 'SSO')]
        [Parameter(ParameterSetName = 'Browser')]
        [Parameter(ParameterSetName = 'Credential')]
        [Parameter(ParameterSetName = 'CredentialExplicit')]
        [Parameter(ParameterSetName = 'PhoneSignIn')]
        [ValidateRange(30, 1800)]
        [int]$TimeoutSeconds = 300,

        [Parameter(ParameterSetName = 'SSO')]
        [Parameter(ParameterSetName = 'Browser')]
        [string]$BrowserPath,

        [Parameter(ParameterSetName = 'SSO')]
        [Parameter(ParameterSetName = 'Browser')]
        [string]$ProfilePath,

        [Parameter(ParameterSetName = 'Browser')]
        [Alias('Reset')]
        [switch]$ResetProfile,

        [Parameter(ParameterSetName = 'Browser')]
        [switch]$PrivateSession,

        [Parameter(ParameterSetName = 'Browser')]
        [Parameter(ParameterSetName = 'Manual')]
        [Parameter(ParameterSetName = 'WebSession')]
        [Parameter(ParameterSetName = 'EstsPlainText')]
        [Parameter(ParameterSetName = 'EstsSecureString')]
        [Parameter(ParameterSetName = 'Credential')]
        [Parameter(ParameterSetName = 'CredentialExplicit')]
        [Parameter(ParameterSetName = 'TemporaryAccessPass')]
        [Parameter(ParameterSetName = 'PhoneSignIn')]
        [Parameter(ParameterSetName = 'SoftwarePasskey')]
        [Parameter(ParameterSetName = 'SSO')]
        [string]$UserAgent,

        [Parameter(ParameterSetName = 'Browser')]
        [Parameter(ParameterSetName = 'Manual')]
        [Parameter(ParameterSetName = 'WebSession')]
        [Parameter(ParameterSetName = 'EstsPlainText')]
        [Parameter(ParameterSetName = 'EstsSecureString')]
        [Parameter(ParameterSetName = 'Credential')]
        [Parameter(ParameterSetName = 'CredentialExplicit')]
        [Parameter(ParameterSetName = 'TemporaryAccessPass')]
        [Parameter(ParameterSetName = 'PhoneSignIn')]
        [Parameter(ParameterSetName = 'SoftwarePasskey')]
        [switch]$SkipValidation,

        [Parameter(ParameterSetName = 'SSO')]
        [switch]$SSO,

        [Parameter(ParameterSetName = 'SSO')]
        [switch]$Visible,

        [Parameter(Mandatory, ParameterSetName = 'ResetWebSession')]
        [switch]$ResetWebSession
    )

    process {
        function ConvertTo-PlainTextSecret {
            param(
                [Parameter(Mandatory)]
                [System.Security.SecureString]$SecureString
            )

            $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($SecureString)
            try {
                [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
            }
            finally {
                [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
            }
        }

        function Resolve-EstsAuthenticationArtifact {
            param($Artifact)

            if ($null -eq $Artifact) {
                return [pscustomobject]@{
                    EstsAuthCookieValue = $null
                    WebSession          = $null
                }
            }

            if ($Artifact -is [string]) {
                return [pscustomobject]@{
                    EstsAuthCookieValue = [string]$Artifact
                    WebSession          = $null
                }
            }

            return [pscustomobject]@{
                EstsAuthCookieValue = if ($Artifact.PSObject.Properties['EstsAuthCookieValue']) { [string]$Artifact.EstsAuthCookieValue } else { $null }
                WebSession          = if ($Artifact.PSObject.Properties['WebSession']) { $Artifact.WebSession } else { $null }
            }
        }

        $connectionGuard = @{
            Epoch = $script:purviewDisconnectEpoch
            ConnectionRevision = $script:purviewConnectionRevision
        }
        $resolvedUserAgent = if (-not [string]::IsNullOrWhiteSpace($UserAgent)) { $UserAgent } else { Get-PurviewDefaultUserAgent }

        switch ($PSCmdlet.ParameterSetName) {
            'SSO' {
                $ErrorActionPreference = 'Stop'
                if (-not $SSO) { throw 'Specify -SSO to use the dedicated SSO profile.' }
                if ($PSBoundParameters.ContainsKey('TenantId') -and ($TenantId -cnotmatch '\A[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\z' -or [guid]$TenantId -eq [guid]::Empty)) {
                    throw 'When supplied, -TenantId must be a nonempty tenant GUID.'
                }
                if (-not $PSBoundParameters.ContainsKey('TimeoutSeconds')) { $TimeoutSeconds = if ($Visible) { 180 } else { 30 } }
                $launch = @{
                    SSO = $true
                    Visible = $Visible
                    SsoTenantId = $TenantId
                    TimeoutSeconds = $TimeoutSeconds
                    BrowserPath = $BrowserPath
                    ProfilePath = $ProfilePath
                    UserAgent = if (-not [string]::IsNullOrWhiteSpace($UserAgent)) { $UserAgent }
                }
                return Connect-PurviewBrowserSession -Launch $launch -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $resolvedUserAgent -SkipValidation:$SkipValidation
            }
            'ResetWebSession' {
                return Invoke-PurviewIsolatedConnection -Settings @{
                    ResetWebSession = $ResetWebSession
                    ConnectionGuard = $connectionGuard
                }
            }
            'Manual' {
                $manualParams = @{
                    SccAuth        = $SccAuth
                    TenantId       = $TenantId
                    ClientVersion  = $ClientVersion
                    UserAgent      = $UserAgent
                    SkipValidation = $SkipValidation
                }
                if ($PSBoundParameters.ContainsKey('Xsrf')) {
                    $manualParams.Xsrf = $Xsrf
                }
                return Set-PurviewConnectionSettings @manualParams
            }
            'WebSession' {
                return Set-PurviewConnectionSettings -WebSession $WebSession -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $UserAgent -SkipValidation:$SkipValidation -AuthSource 'WebSession'
            }
            'EstsPlainText' {
                if ([string]::IsNullOrWhiteSpace($EstsAuthCookieValue)) {
                    throw 'The supplied ESTS authentication cookie value is empty.'
                }
                return Connect-PurviewAuthArtifactSet -ConnectionGuard $connectionGuard -EstsAuthCookieValue $EstsAuthCookieValue -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $resolvedUserAgent -SkipValidation:$SkipValidation -AuthSource 'ESTSAUTHPERSISTENT' -AuthFlow 'EstsCookie' -FailureLabel 'ESTS cookie authentication'
            }
            'EstsSecureString' {
                $plainEsts = ConvertTo-PlainTextSecret -SecureString $SecureEstsAuthCookieValue
                if ([string]::IsNullOrWhiteSpace($plainEsts)) {
                    throw 'The supplied ESTS authentication cookie value is empty.'
                }
                return Connect-PurviewAuthArtifactSet -ConnectionGuard $connectionGuard -EstsAuthCookieValue $plainEsts -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $resolvedUserAgent -SkipValidation:$SkipValidation -AuthSource 'ESTSAUTHPERSISTENT' -AuthFlow 'EstsCookie' -FailureLabel 'ESTS cookie authentication'
            }
            'Credential' {
                $credentialAuthParams = @{
                    Username  = $Credential.UserName
                    Password  = $Credential.Password
                    UserAgent = $resolvedUserAgent
                }
                if ($PSBoundParameters.ContainsKey('TimeoutSeconds')) {
                    $credentialAuthParams.TimeoutSeconds = $TimeoutSeconds
                }
                if (-not [string]::IsNullOrWhiteSpace($TotpSecret)) {
                    $credentialAuthParams.TotpSecret = $TotpSecret
                }
                if (-not [string]::IsNullOrWhiteSpace($MfaMethod)) {
                    $credentialAuthParams.MfaMethod = $MfaMethod
                }
                if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
                    $credentialAuthParams.TenantId = $TenantId
                }

                $estsAuth = Resolve-EstsAuthenticationArtifact -Artifact (Invoke-PurviewCredentialAuthentication @credentialAuthParams)
                return Connect-PurviewAuthArtifactSet -ConnectionGuard $connectionGuard -EstsAuthCookieValue $estsAuth.EstsAuthCookieValue -EstsWebSession $estsAuth.WebSession -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $resolvedUserAgent -SkipValidation:$SkipValidation -AuthSource 'ESTSAUTHPERSISTENT' -AuthFlow 'Credential' -FailureLabel 'Credential authentication'
            }
            'CredentialExplicit' {
                $resolvedUsername = $Username
                if (-not $resolvedUsername) {
                    $resolvedUsername = Read-Host 'Username'
                }
                if (-not $resolvedUsername) {
                    throw 'No username provided.'
                }

                $credentialAuthParams = @{
                    Username  = $resolvedUsername
                    Password  = $Password
                    UserAgent = $resolvedUserAgent
                }
                if ($PSBoundParameters.ContainsKey('TimeoutSeconds')) {
                    $credentialAuthParams.TimeoutSeconds = $TimeoutSeconds
                }
                if (-not [string]::IsNullOrWhiteSpace($TotpSecret)) {
                    $credentialAuthParams.TotpSecret = $TotpSecret
                }
                if (-not [string]::IsNullOrWhiteSpace($MfaMethod)) {
                    $credentialAuthParams.MfaMethod = $MfaMethod
                }
                if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
                    $credentialAuthParams.TenantId = $TenantId
                }

                $estsAuth = Resolve-EstsAuthenticationArtifact -Artifact (Invoke-PurviewCredentialAuthentication @credentialAuthParams)
                return Connect-PurviewAuthArtifactSet -ConnectionGuard $connectionGuard -EstsAuthCookieValue $estsAuth.EstsAuthCookieValue -EstsWebSession $estsAuth.WebSession -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $resolvedUserAgent -SkipValidation:$SkipValidation -AuthSource 'ESTSAUTHPERSISTENT' -AuthFlow 'Credential' -FailureLabel 'Credential authentication'
            }
            'TemporaryAccessPass' {
                $resolvedUsername = $Username
                if (-not $resolvedUsername) {
                    $resolvedUsername = Read-Host 'Username'
                }
                if (-not $resolvedUsername) {
                    throw 'No username provided.'
                }

                $resolvedTenantId = if ($TenantId) { $TenantId } else { Resolve-PurviewTenantIdFromUsername -Username $resolvedUsername -UserAgent $resolvedUserAgent }
                $estsAuth = Resolve-EstsAuthenticationArtifact -Artifact (Invoke-PurviewTemporaryAccessPassAuthentication -Username $resolvedUsername -TemporaryAccessPass $TemporaryAccessPass -TenantId $resolvedTenantId -UserAgent $resolvedUserAgent)
                return Connect-PurviewAuthArtifactSet -ConnectionGuard $connectionGuard -EstsAuthCookieValue $estsAuth.EstsAuthCookieValue -EstsWebSession $estsAuth.WebSession -TenantId $resolvedTenantId -ClientVersion $ClientVersion -UserAgent $resolvedUserAgent -SkipValidation:$SkipValidation -AuthSource 'ESTSAUTHPERSISTENT' -AuthFlow 'TemporaryAccessPass' -FailureLabel 'Temporary Access Pass authentication'
            }
            'PhoneSignIn' {
                $resolvedUsername = $Username
                if (-not $resolvedUsername) {
                    $resolvedUsername = Read-Host 'Username'
                }
                if (-not $resolvedUsername) {
                    throw 'No username provided.'
                }

                $phoneParams = @{
                    Username  = $resolvedUsername
                    UserAgent = $resolvedUserAgent
                }
                if ($PSBoundParameters.ContainsKey('TimeoutSeconds')) {
                    $phoneParams.TimeoutSeconds = $TimeoutSeconds
                }
                if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
                    $phoneParams.TenantId = $TenantId
                }

                $estsAuth = Resolve-EstsAuthenticationArtifact -Artifact (Invoke-PurviewPhoneSignInAuthentication @phoneParams)
                return Connect-PurviewAuthArtifactSet -ConnectionGuard $connectionGuard -EstsAuthCookieValue $estsAuth.EstsAuthCookieValue -EstsWebSession $estsAuth.WebSession -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $resolvedUserAgent -SkipValidation:$SkipValidation -AuthSource 'ESTSAUTHPERSISTENT' -AuthFlow 'PhoneSignIn' -FailureLabel 'Phone sign-in'
            }
            'SoftwarePasskey' {
                $passkeyParams = @{
                    KeyFilePath        = $KeyFilePath
                    KeyVaultApiVersion = $KeyVaultApiVersion
                    UserAgent          = $resolvedUserAgent
                }
                if ($KeyVaultTenantId) {
                    $passkeyParams.KeyVaultTenantId = $KeyVaultTenantId
                }
                if ($KeyVaultClientId) {
                    $passkeyParams.KeyVaultClientId = $KeyVaultClientId
                }
                if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
                    $passkeyParams.TenantId = $TenantId
                }

                $portalSession = Invoke-PurviewPasskeyAuthentication @passkeyParams
                return Connect-PurviewAuthArtifactSet -ConnectionGuard $connectionGuard -PortalWebSession $portalSession -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $resolvedUserAgent -SkipValidation:$SkipValidation -AuthSource 'PortalCookies' -AuthFlow 'SoftwarePasskey' -FailureLabel 'Software passkey authentication'
            }
            default {
                return Connect-PurviewPortalByBrowser -Username $Username -TenantId $TenantId -ClientVersion $ClientVersion -TimeoutSeconds $TimeoutSeconds -BrowserPath $BrowserPath -ProfilePath $ProfilePath -ResetProfile:$ResetProfile -PrivateSession:$PrivateSession -UserAgent $UserAgent -SkipValidation:$SkipValidation
            }
        }
    }
}
