#region Private Helper Functions

function Get-PurviewTotpCode {
    <#
    .SYNOPSIS
        Computes a TOTP code from a base32-encoded secret.
    #>
    param(
        [Parameter(Mandatory)]
        [string]$Secret,
        [ValidateSet(6, 8)][int]$Digits = 6,
        [ValidateRange(1, 2147483647)][int]$Period = 30,
        [Nullable[DateTimeOffset]]$Timestamp
    )

    # Decode base32
    $base32Chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"
    $Secret = $Secret.Trim()
    if ($Secret.StartsWith('otpauth:', [StringComparison]::OrdinalIgnoreCase)) {
        $uri = $null
        if (-not [uri]::TryCreate($Secret, [UriKind]::Absolute, [ref]$uri) -or $uri.Host -ne 'totp') {
            throw 'Expected an otpauth TOTP URI.'
        }
        $query = ConvertFrom-PurviewAuthQueryString -Query $uri.Query
        $secrets = @($query.GetValues('secret'))
        if ($secrets.Count -ne 1 -or [string]::IsNullOrWhiteSpace($secrets[0])) {
            throw 'The otpauth URI must contain one Base32 secret.'
        }
        if ($query['algorithm'] -and $query['algorithm'] -ne 'SHA1') {
            throw 'Only SHA1 TOTP secrets are supported.'
        }
        $uriDigits = $query['digits']
        if ($null -ne $uriDigits) {
            if ($uriDigits -cnotmatch '\A[68]\z') { throw 'The otpauth URI digits value must be 6 or 8.' }
            if (-not $PSBoundParameters.ContainsKey('Digits')) { $Digits = [int]$uriDigits }
        }
        $uriPeriod = $query['period']
        if ($null -ne $uriPeriod) {
            $parsedPeriod = 0
            if ($uriPeriod -cnotmatch '\A[0-9]+\z' -or -not [int]::TryParse($uriPeriod, [ref]$parsedPeriod) -or $parsedPeriod -le 0) {
                throw 'The otpauth URI period must be a positive integer.'
            }
            if (-not $PSBoundParameters.ContainsKey('Period')) { $Period = $parsedPeriod }
        }
        $Secret = $secrets[0]
    }
    $normalizedSecret = $Secret.ToUpperInvariant() -replace '\s', ''
    $cleanSecret = $normalizedSecret.TrimEnd('=')
    $padding = $normalizedSecret.Length - $cleanSecret.Length
    if ($cleanSecret.Contains('=') -or ($padding -gt 0 -and
            ($padding -ne ((8 - $cleanSecret.Length % 8) % 8) -or $padding -notin @(1, 3, 4, 6)))) {
        throw 'The Base32 TOTP secret has invalid padding.'
    }
    if ($cleanSecret.Length -eq 0 -or $cleanSecret.Length % 8 -in @(1, 3, 6)) {
        throw 'The Base32 TOTP secret has an invalid length.'
    }
    $bits = ""
    foreach ($c in $cleanSecret.ToCharArray()) {
        $idx = $base32Chars.IndexOf($c)
        if ($idx -lt 0) { throw 'The TOTP secret contains an invalid Base32 character.' }
        $bits += [Convert]::ToString($idx, 2).PadLeft(5, '0')
    }
    if ($bits.Substring($bits.Length - ($bits.Length % 8)).Contains('1')) {
        throw 'The Base32 TOTP secret has nonzero padding bits.'
    }
    $keyBytes = [byte[]]::new([Math]::Floor($bits.Length / 8))
    for ($i = 0; $i -lt $keyBytes.Length; $i++) {
        $keyBytes[$i] = [Convert]::ToByte($bits.Substring($i * 8, 8), 2)
    }

    # Time counter
    if ($null -eq $Timestamp) { $Timestamp = [DateTimeOffset]::UtcNow }
    $epoch = [long][Math]::Floor($Timestamp.ToUnixTimeSeconds() / $Period)
    $counterBytes = [BitConverter]::GetBytes($epoch)
    if ([BitConverter]::IsLittleEndian) { [Array]::Reverse($counterBytes) }

    # HMAC-SHA1
    $hmac = New-Object System.Security.Cryptography.HMACSHA1(, $keyBytes)
    try {
        $hash = $hmac.ComputeHash($counterBytes)
    } finally {
        $hmac.Dispose()
    }

    # Dynamic truncation
    $offset = $hash[$hash.Length - 1] -band 0x0F
    $code = (([int]$hash[$offset] -band 0x7F) -shl 24) -bor
    ([int]$hash[$offset + 1] -shl 16) -bor
    ([int]$hash[$offset + 2] -shl 8) -bor
    [int]$hash[$offset + 3]

    return ($code % [int][Math]::Pow(10, $Digits)).ToString("D$Digits", [Globalization.CultureInfo]::InvariantCulture)
}

function Test-PurviewMfaAuthSucceeded {
    param($Response)

    if (-not $Response) {
        return $false
    }

    if ($Response.ResultValue -eq 'AuthenticationSucceeded') {
        return $true
    }

    if ($Response.Success -eq $true -and $Response.ResultValue -eq 'Success') {
        return $true
    }

    return $false
}

function Get-PurviewEstsApiHeaderSet {
    param($AuthState)

    $headers = @{}
    if (-not $AuthState) {
        return $headers
    }

    if ($AuthState.canary) {
        $headers['canary'] = [string]$AuthState.canary
    }

    if ($AuthState.correlationId) {
        $headers['client-request-id'] = [string]$AuthState.correlationId
    }

    if ($null -ne $AuthState.hpgid) {
        $headers['hpgid'] = [string]$AuthState.hpgid
    }

    if ($null -ne $AuthState.hpgact) {
        $headers['hpgact'] = [string]$AuthState.hpgact
    }

    $headers['Accept'] = 'application/json'
    $headers['X-Requested-With'] = 'XMLHttpRequest'

    return $headers
}

function Test-PurviewProcessAuthRetryableError {
    param($ParsedState)

    if (-not $ParsedState) {
        return $false
    }

    if ($ParsedState.iErrorCode -notin @(90014, 9000410)) {
        return $false
    }

    $message = [string]$ParsedState.strServiceExceptionMessage
    return (
        $message -match "required field .*request.* missing" -or
        $message -match 'Malformed JSON'
    )
}

function Get-PurviewProcessAuthRequestBody {
    param(
        [Parameter(Mandatory)]
        [string]$SelectedMethod,
        [Parameter(Mandatory)]
        [string]$Username,
        [Parameter(Mandatory)]
        [string]$ProcessRequest,
        [Parameter(Mandatory)]
        $BeginAuth,
        [Parameter(Mandatory)]
        $AuthState,
        [Nullable[long]]$MfaLastPollStart,
        [Nullable[long]]$MfaLastPollEnd
    )

    if ($SelectedMethod -eq 'PhoneAppNotification') {
        $body = [ordered]@{
            type               = 22
            request            = $ProcessRequest
            mfaAuthMethod      = $SelectedMethod
            login              = $Username
            flowToken          = $BeginAuth.FlowToken
            hpgrequestid       = $AuthState.correlationId
            sacxt              = ''
            hideSmsInMfaProofs = 'false'
            canary             = $AuthState.canary
        }

        if ($null -ne $MfaLastPollStart) {
            $body['mfaLastPollStart'] = [string]$MfaLastPollStart
        }

        if ($null -ne $MfaLastPollEnd) {
            $body['mfaLastPollEnd'] = [string]$MfaLastPollEnd
        }

        if ($null -ne $AuthState.i19) {
            $body['i19'] = [string]$AuthState.i19
        }

        return $body
    }

    return @{
        type      = 22
        FlowToken = $BeginAuth.FlowToken
        request   = $ProcessRequest
        ctx       = $BeginAuth.Ctx
    } | ConvertTo-Json
}

function Get-PurviewAuthStateFromResponse {
    param($Response)

    if ($null -eq $Response -or [string]::IsNullOrWhiteSpace($Response.Content)) {
        return $null
    }

    $content = [string]$Response.Content
    if ($content.TrimStart().StartsWith('{') -or $content -match '\$Config\s*=\s*\{') {
        return Get-PurviewLoginPageConfig -Content $content
    }

    return $null
}

function Resolve-PurviewAuthAbsoluteUri {
    param(
        [Parameter(Mandatory)]
        [string]$Uri,
        [string]$BaseUri = 'https://login.microsoftonline.com/'
    )

    if ([string]::IsNullOrWhiteSpace($Uri)) {
        return $null
    }

    $absolute = $null
    if (-not [uri]::TryCreate([uri]$BaseUri, $Uri, [ref]$absolute)) {
        throw 'Entra returned an invalid authentication URL.'
    }
    return $absolute.AbsoluteUri
}

function Get-PurviewBestEstsCookieValue {
    param(
        [Parameter(Mandatory)]
        [Microsoft.PowerShell.Commands.WebRequestSession]$Session
    )

    $allCookies = @($Session.Cookies.GetCookies('https://login.microsoftonline.com'))

    $bestCookie = @(
        $allCookies | Where-Object Name -EQ 'ESTSAUTH'
        $allCookies | Where-Object Name -EQ 'ESTSAUTHPERSISTENT'
        $allCookies | Where-Object Name -EQ 'ESTSAUTHLIGHT'
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_.Value) } | Sort-Object { $_.Value.Length } -Descending | Select-Object -First 1

    return $bestCookie.Value
}

function ConvertTo-PurviewFormUrlEncodedBody {
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Data
    )

    return (@(
            foreach ($entry in $Data.GetEnumerator()) {
                "$([uri]::EscapeDataString([string]$entry.Key))=$([uri]::EscapeDataString([string]$entry.Value))"
            }
        ) -join '&')
}

function Get-PurviewHtmlFormPost {
    param($Response)

    if ($null -eq $Response -or [string]::IsNullOrWhiteSpace($Response.Content)) {
        return $null
    }

    $actionMatch = [regex]::Match($Response.Content, 'action="([^"]+)"')
    if (-not $actionMatch.Success) {
        return $null
    }

    $action = $actionMatch.Groups[1].Value

    $fields = [ordered]@{}
    foreach ($match in [regex]::Matches($Response.Content, '<input[^>]+name="([^"]+)"[^>]+value="([^"]*)"')) {
        $fields[$match.Groups[1].Value] = $match.Groups[2].Value
    }

    if ($fields.Count -eq 0) {
        return $null
    }

    return [pscustomobject]@{
        Action = $action
        Fields = $fields
        Body   = ConvertTo-PurviewFormUrlEncodedBody -Data $fields
    }
}

function Test-PurviewSecurityPortalFormPostResponse {
    param($Response)

    if ($null -eq $Response -or $null -eq $Response.InputFields) {
        return $false
    }

    $requiredFields = @('code', 'id_token', 'state', 'session_state', 'correlation_id')
    $inputNames = @($Response.InputFields | Where-Object { $_.name } | Select-Object -ExpandProperty name)

    foreach ($field in $requiredFields) {
        if ($inputNames -notcontains $field) {
            return $false
        }
    }

    return $true
}

function Complete-PurviewSecurityPortalFormPost {
    param(
        $Response,
        [Parameter(Mandatory)]
        [Microsoft.PowerShell.Commands.WebRequestSession]$Session
    )

    $requiredFields = @('code', 'id_token', 'state', 'session_state', 'correlation_id')
    $body = @{}
    foreach ($field in $requiredFields) {
        $body[$field] = $Response.InputFields | Where-Object name -EQ $field | Select-Object -ExpandProperty value
    }

    $postUri = if ($Response.BaseResponse -and $Response.BaseResponse.ResponseUri) {
        $Response.BaseResponse.ResponseUri.GetLeftPart([System.UriPartial]::Path)
    } else {
        'https://purview.microsoft.com/'
    }

    if ($postUri -ne 'https://purview.microsoft.com/') { throw 'Unexpected Purview form destination.' }
    Write-Verbose 'Completing the portal form submission.'
    return Invoke-PurviewRedirectCapturingWebRequest -Method Post -Uri $postUri -Body $body -WebSession $Session
}

function Resolve-PurviewAuthenticationResponse {
    param(
        $Response,
        [Parameter(Mandatory)]
        [Microsoft.PowerShell.Commands.WebRequestSession]$Session
    )

    $currentResponse = $Response

    for ($redirectCount = 0; $redirectCount -lt 5 -and $null -ne $currentResponse; $redirectCount++) {
        $location = Get-PurviewResponseLocation -Response $currentResponse
        $authState = if (-not $location) { Get-PurviewAuthStateFromResponse -Response $currentResponse }
        if (-not $location) {
            Assert-PurviewAuthResponseSuccess -Response $currentResponse -AuthState $authState
        }
        if ($authState) {
            return [pscustomobject]@{
                AuthState = $authState
                Response  = $currentResponse
            }
        }

        if (-not $location -and $currentResponse.StatusCode -in 200..299 -and
            (Test-PurviewSecurityPortalFormPostResponse -Response $currentResponse)) {
            $currentResponse = Complete-PurviewSecurityPortalFormPost -Response $currentResponse -Session $Session
            if (-not (Get-PurviewResponseLocation -Response $currentResponse)) {
                Assert-PurviewAuthResponseSuccess -Response $currentResponse
            }
            break
        }

        if (-not $location) {
            break
        }
        if ($redirectCount -eq 4) { throw 'Entra exceeded the authentication redirect limit.' }

        $baseUri = if ($currentResponse.BaseResponse.RequestMessage.RequestUri) {
            $currentResponse.BaseResponse.RequestMessage.RequestUri
        }
        elseif ($currentResponse.BaseResponse -and $currentResponse.BaseResponse.ResponseUri) {
            $currentResponse.BaseResponse.ResponseUri
        } else {
            [uri]'https://login.microsoftonline.com/'
        }

        $nextUri = $null
        if (-not [uri]::TryCreate($baseUri, $location, [ref]$nextUri)) { throw 'Entra returned an invalid authentication redirect.' }
        $null = Assert-PurviewPasskeyEntraUri $nextUri
        Write-Verbose 'Following authentication redirect.'
        $currentResponse = Invoke-PurviewRedirectCapturingWebRequest -Method Get -Uri $nextUri -WebSession $Session -AllowHttpErrorResponse
    }

    return [pscustomobject]@{
        AuthState = (Get-PurviewAuthStateFromResponse -Response $currentResponse)
        Response  = $currentResponse
    }
}

function Get-PurviewSupportedMfaOption {
    param($AuthState)

    $descriptions = @{
        PhoneAppOTP          = 'Authenticator app code'
        PhoneAppNotification = 'Authenticator app approval'
        OneWaySMS            = 'Text message code'
    }

    $supportedMethods = [ordered]@{}
    foreach ($proof in @($AuthState.arrUserProofs)) {
        if (-not $proof.authMethodId -or -not $descriptions.ContainsKey($proof.authMethodId)) {
            continue
        }

        if ($supportedMethods.Contains($proof.authMethodId)) {
            continue
        }

        $supportedMethods[$proof.authMethodId] = [pscustomobject]@{
            AuthMethodId = $proof.authMethodId
            Description  = $descriptions[$proof.authMethodId]
            IsDefault    = [bool]$proof.isDefault
        }
    }

    return @(
        $supportedMethods.Values | Sort-Object -Property @(
            @{ Expression = { if ($_.IsDefault) { 0 } else { 1 } } },
            @{ Expression = { $_.AuthMethodId } }
        )
    )
}

function Select-PurviewMfaMethod {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '')]
    param(
        [Parameter(Mandatory)]
        [object[]]$SupportedMethods,
        [string]$PreferredMethod,
        [string]$TotpSecret
    )

    $supportedMethodIds = @($SupportedMethods | ForEach-Object AuthMethodId)

    if ($PreferredMethod) {
        if ($supportedMethodIds -contains $PreferredMethod) {
            return $PreferredMethod
        }

        throw "Requested MFA method '$PreferredMethod' is not offered for this sign-in. Supported methods: $($supportedMethodIds -join ', ')."
    }

    if ($TotpSecret -and $supportedMethodIds -contains 'PhoneAppOTP') {
        return 'PhoneAppOTP'
    }

    if ($SupportedMethods.Count -eq 1) {
        return $SupportedMethods[0].AuthMethodId
    }

    Write-Host 'Available MFA methods:'
    for ($i = 0; $i -lt $SupportedMethods.Count; $i++) {
        $method = $SupportedMethods[$i]
        $defaultSuffix = if ($method.IsDefault) { ' [default]' } else { '' }
        Write-Host "  [$($i + 1)] $($method.Description) ($($method.AuthMethodId))$defaultSuffix"
    }

    while ($true) {
        $selection = Read-Host "Select MFA method [1-$($SupportedMethods.Count)]"
        $index = 0
        if ([int]::TryParse($selection, [ref]$index) -and $index -ge 1 -and $index -le $SupportedMethods.Count) {
            return $SupportedMethods[$index - 1].AuthMethodId
        }

        Write-Host 'Invalid selection. Try again.'
    }
}

#endregion

function Invoke-PurviewCredentialAuthentication {
    <#
    .SYNOPSIS
        Performs username/password plus optional MFA authentication against Entra ID and
        returns the resulting ESTS authentication cookie value.

    .DESCRIPTION
        Implements the full Entra ID web login flow programmatically: submits credentials to the
        /authorize endpoint, handles MFA challenges via the SAS (Server Authentication State) endpoints,
        and processes interrupt pages (KMSI, CMSI, ConvergedSignIn).

        This is an internal function used by Connect-PurviewPortal.

        Supported MFA methods:
          - PhoneAppOTP: Authenticator app TOTP code (computed automatically from -TotpSecret)
          - PhoneAppNotification: Push notification (polls for user approval, displays number match)
          - OneWaySMS: SMS code (prompts user to enter code from phone)

    .PARAMETER Username
        The user principal name (e.g., admin@contoso.com).

    .PARAMETER Password
        The password as a SecureString. The plain-text value is materialized only
        immediately before it is submitted to the Entra ID sign-in form.

    .PARAMETER TotpSecret
        Base32-encoded TOTP secret for automatic MFA code generation.
        This is the secret from the QR code when setting up Microsoft Authenticator
        (otpauth://totp/...?secret=JBSWY3DPEHPK3PXP).
        If not provided and MFA is required, the function will attempt push notification
        or prompt for a code.

    .PARAMETER MfaMethod
        Preferred MFA method. Valid values: PhoneAppOTP, PhoneAppNotification, OneWaySMS.
        If not specified, PhoneAppOTP is auto-selected only when -TotpSecret is provided and
        that method is actually offered. Otherwise, the function chooses the only supported inline
        method or prompts you when multiple supported inline methods are available.

    .PARAMETER TimeoutSeconds
        Maximum time to wait for MFA approval or verification to complete.

    .PARAMETER UserAgent
        User-Agent string for HTTP requests.

    .EXAMPLE
        $password = ConvertTo-SecureString "MyPassword" -AsPlainText -Force
        Invoke-PurviewCredentialAuthentication -Username "admin@contoso.com" -Password $password -TotpSecret "JBSWY3DPEHPK3PXP"

        Authenticates with a SecureString password and returns the ESTS authentication artifacts.

    .OUTPUTS
        PSCustomObject - contains the ESTS authentication cookie value and the authenticated web session.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Username,

        [Parameter(Mandatory)]
        [SecureString]$Password,

        [string]$TotpSecret,

        [ValidateSet('PhoneAppOTP', 'PhoneAppNotification', 'OneWaySMS')]
        [string]$MfaMethod,

        [ValidateRange(30, 1800)]
        [int]$TimeoutSeconds = 300,

        [string]$TenantId,

        [string]$UserAgent = (Get-PurviewDefaultUserAgent)
    )

    #region Establish session and initiate authentication flow
    $session = New-Object Microsoft.PowerShell.Commands.WebRequestSession
    $session.UserAgent = $UserAgent

    Write-Verbose 'Initiating credential authentication.'
    $loginStateParams = @{ WebSession = $session; Username = $Username; UserAgent = $UserAgent }
    if (-not [string]::IsNullOrWhiteSpace($TenantId)) { $loginStateParams.TenantId = $TenantId }
    $loginState = Get-PurviewPortalLoginState @loginStateParams
    $sessionInfo = $loginState.Config
    if (-not $sessionInfo) {
        throw 'Unexpected response from the Purview portal Entra sign-in bootstrap.'
    }

    if (-not $sessionInfo.urlPost) {
        if ($sessionInfo.sErrorCode) {
            throw "Authentication bootstrap failed. $(Get-PurviewSafeFailureDetail -ServiceCode $sessionInfo.sErrorCode)"
        }
        throw "Unexpected response: no urlPost in login page configuration."
    }
    Write-Verbose "Login page loaded (pgid: $($sessionInfo.pgid))"
    #endregion

    #region Submit credentials (type=11 = password)
    Write-Host "Submitting credentials for $Username..."
    $passwordHandle = [IntPtr]::Zero
    $plainPassword = $null

    try {
        $passwordHandle = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($Password)
        $plainPassword = [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($passwordHandle)

        $credBody = @{
            login        = $Username
            loginfmt     = $Username
            passwd       = $plainPassword
            type         = 11
            ps           = 2
            LoginOptions = 3
            flowToken    = $sessionInfo.sFT
            ctx          = $sessionInfo.sCtx
            canary       = $sessionInfo.canary
            hpgrequestid = $sessionInfo.correlationId
        }

        $credResponse = Invoke-PurviewRedirectCapturingWebRequest -Method Post `
            -Uri (Assert-PurviewPasskeyEntraUri (Resolve-PurviewAuthAbsoluteUri -Uri $sessionInfo.urlPost)) `
            -Body $credBody `
            -WebSession $session -MaximumRedirection 0 -AllowHttpErrorResponse
    } finally {
        $plainPassword = $null
        if ($passwordHandle -ne [IntPtr]::Zero) {
            [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($passwordHandle)
        }
    }

    $credOutcome = Resolve-PurviewAuthenticationResponse -Response $credResponse -Session $session
    $authState = $credOutcome.AuthState
    if (-not $authState) {
        throw "Unexpected response after credential submission."
    }

    # Check for credential errors
    if ($authState.sErrorCode) {
        $errorMessages = @{
            '50126' = "Invalid username or password."
            '50053' = "Account is locked. Too many failed sign-in attempts."
            '50057' = "Account is disabled."
            '50055' = "Password has expired."
            '50056' = "Invalid or null password."
            '53003' = "Blocked by Conditional Access policy."
            '50034' = "User account not found."
        }
        $msg = $errorMessages[$authState.sErrorCode]
        if (-not $msg) { $msg = 'The service rejected credential authentication.' }
        throw "Authentication failed. $msg $(Get-PurviewSafeFailureDetail -ServiceCode $authState.sErrorCode)"
    }

    Write-Verbose 'Credential submission succeeded.'
    #endregion

    #region Handle MFA challenge (ConvergedTFA)
    if ($authState.pgid -eq 'ConvergedTFA') {
        Write-Host "MFA required."
        $sasHeaders = Get-PurviewEstsApiHeaderSet -AuthState $authState

        # Determine MFA method
        $supportedMethods = Get-PurviewSupportedMfaOption -AuthState $authState
        if (-not $supportedMethods) {
            $offeredMethods = @($authState.arrUserProofs | ForEach-Object authMethodId | Sort-Object -Unique)
            $offeredMethodsText = if ($offeredMethods) { $offeredMethods -join ', ' } else { 'none returned by service' }
            throw "No supported inline MFA methods were offered for this sign-in. Offered methods: $offeredMethodsText. Use Connect-PurviewPortal for passkey-based methods."
        }

        $selectedMethod = Select-PurviewMfaMethod -SupportedMethods $supportedMethods -PreferredMethod $MfaMethod -TotpSecret $TotpSecret

        Write-Host "Using MFA method: $selectedMethod"
        Write-Verbose "Available methods: $(($supportedMethods | ForEach-Object { $_.AuthMethodId }) -join ', ')"

        $beginAuth = Invoke-PurviewSasBeginAuth -SelectedMethod $selectedMethod -AuthState $authState -Session $session -Headers $sasHeaders -BeginAuthUri 'https://login.microsoftonline.com/common/SAS/BeginAuth' -FailureLabel 'MFA'

        # Get the verification code based on method
        $verificationCode = $null
        $processAuthPollStart = $null
        $processAuthPollEnd = $null

        switch ($selectedMethod) {
            'PhoneAppOTP' {
                if ($TotpSecret) {
                    $verificationCode = Get-PurviewTotpCode -Secret $TotpSecret
                    Write-Verbose 'Computed TOTP code for PhoneAppOTP method.'
                } else {
                    Write-Host "Enter the code from your authenticator app:"
                    $verificationCode = Read-Host "Code"
                }
            }
            'OneWaySMS' {
                Write-Host "An SMS has been sent to your phone."
                Write-Host "Enter the verification code:"
                $verificationCode = Read-Host "Code"
            }
            'PhoneAppNotification' {
                # Push notification - poll for approval
                $entropy = $beginAuth.Entropy
                if ($entropy -and $entropy -gt 0) {
                    Write-Host "Approve the sign-in request in your Authenticator app."
                    Write-Host "Number to match: $entropy" -ForegroundColor Yellow
                } else {
                    Write-Host "Approve the sign-in request in your Authenticator app."
                }

                $pollOutcome = Invoke-PurviewSasPushNotificationPolling -SelectedMethod $selectedMethod -BeginAuth $beginAuth -AuthState $authState -Session $session -Headers $sasHeaders -EndAuthUri 'https://login.microsoftonline.com/common/SAS/EndAuth' -Deadline (Get-Date).AddSeconds($TimeoutSeconds) -FailureLabel 'Push notification' -TimeoutMessage 'Push notification timed out after {0} seconds.'
                $beginAuth = $pollOutcome.BeginAuth
                $processAuthPollStart = $pollOutcome.ProcessAuthPollStart
                $processAuthPollEnd = $pollOutcome.ProcessAuthPollEnd

                Write-Host "Push notification approved."
            }
        }

        # EndAuth - submit verification code (for OTP and SMS methods)
        if ($selectedMethod -ne 'PhoneAppNotification') {
            if (-not $verificationCode) {
                throw "No verification code provided for MFA method $selectedMethod."
            }

            $endBody = @{
                AuthMethodId       = $selectedMethod
                Method             = "EndAuth"
                SessionId          = $beginAuth.SessionId
                FlowToken          = $beginAuth.FlowToken
                Ctx                = $beginAuth.Ctx
                AdditionalAuthData = $verificationCode
                PollCount          = 1
            } | ConvertTo-Json

            Write-Verbose "Calling SAS/EndAuth with verification code..."
            $endAuth = Invoke-PurviewAuthRestMethod -Method Post `
                -Uri "https://login.microsoftonline.com/common/SAS/EndAuth" `
                -Body $endBody -ContentType "application/json" `
                -Headers $sasHeaders `
                -WebSession $session

            if (-not (Test-PurviewMfaAuthSucceeded -Response $endAuth)) {
                throw 'MFA verification failed.'
            }

            Write-Host "MFA verification succeeded."
            $beginAuth = $endAuth  # Carry forward FlowToken for ProcessAuth
        }

        $processOutcome = Invoke-PurviewSasProcessAuth -SelectedMethod $selectedMethod -Username $Username -BeginAuth $beginAuth -AuthState $authState -Session $session -Headers $sasHeaders -ProcessAuthUri 'https://login.microsoftonline.com/common/SAS/ProcessAuth' -MfaLastPollStart $processAuthPollStart -MfaLastPollEnd $processAuthPollEnd
        $processOutcome = $processOutcome.Outcome
        $authState = $processOutcome.AuthState

        if ($authState) {
            Write-Verbose 'ProcessAuth returned an authentication page.'
        } else {
            Write-Verbose 'ProcessAuth completed with a non-JSON terminal response.'
        }
    }

    # Handle ConvergedProofUpRedirect (MFA registration prompt - skip it)
    if ($authState -and $authState.pgid -eq 'ConvergedProofUpRedirect') {
        Write-Verbose "MFA registration prompt detected, attempting to skip..."
        if ($authState.iRemainingDaysToSkipMfaRegistration -and $authState.iRemainingDaysToSkipMfaRegistration -gt 0) {
            $skipBody = @{
                type      = 22
                FlowToken = $authState.sFT
                request   = $authState.sProofUpAuthState
                ctx       = $authState.sProofUpAuthState
            } | ConvertTo-Json
            $skipResponse = Invoke-PurviewRedirectCapturingWebRequest `
                -Method Post `
                -Uri "https://login.microsoftonline.com/common/SAS/ProcessAuth" `
                -Body $skipBody `
                -ContentType "application/json" `
                -Headers (Get-PurviewEstsApiHeaderSet -AuthState $authState) `
                -Session $session -AllowHttpErrorResponse

            $skipResponseState = Get-PurviewAuthStateFromResponse -Response $skipResponse

            if (Test-PurviewProcessAuthRetryableError -ParsedState $skipResponseState) {
                $formSkipBody = @{
                    type         = 22
                    request      = $authState.sProofUpAuthState
                    flowToken    = $authState.sFT
                    ctx          = $authState.sProofUpAuthState
                    canary       = $authState.canary
                    hpgrequestid = $authState.correlationId
                }

                Write-Verbose 'Proof-up skip ProcessAuth returned a retryable request parsing error. Retrying with login-form style field names.'
                $skipResponse = Invoke-PurviewRedirectCapturingWebRequest `
                    -Method Post `
                    -Uri "https://login.microsoftonline.com/common/SAS/ProcessAuth" `
                    -Body $formSkipBody `
                    -Session $session -AllowHttpErrorResponse

                $skipBody = $formSkipBody | ConvertTo-Json
                $skipResponseState = Get-PurviewAuthStateFromResponse -Response $skipResponse
            }

            $skipOutcome = Resolve-PurviewAuthenticationResponse -Response $skipResponse -Session $session
            $authState = $skipOutcome.AuthState
        } else {
            throw "MFA registration is required for this account and cannot be skipped."
        }
    }
    #endregion

    #region Handle interrupt pages (CmsiInterrupt, KmsiInterrupt, ConvergedSignIn)
    $interruptState = $authState

    $interruptHandlers = @{
        "CmsiInterrupt"   = @{
            Uri    = "https://login.microsoftonline.com/appverify"
            Method = "Post"
            Body   = { @{
                    ContinueAuth    = "true"
                    i19             = Get-Random -Minimum 1000 -Maximum 9999
                    canary          = $interruptState.canary
                    iscsrfspeedbump = "false"
                    flowToken       = $interruptState.sFT
                    hpgrequestid    = $interruptState.correlationId
                    ctx             = $interruptState.sCtx
                } }
        }
        "KmsiInterrupt"   = @{
            Uri    = "https://login.microsoftonline.com/kmsi"
            Method = "Post"
            Body   = { @{
                    LoginOptions = 1
                    type         = 28
                    ctx          = $interruptState.sCtx
                    hpgrequestid = $interruptState.correlationId
                    flowToken    = $interruptState.sFT
                    canary       = $interruptState.canary
                    i19          = 4130
                } }
        }
        "ConvergedSignIn" = @{
            Uri    = {
                $sessionId = if ($null -ne $interruptState.arrSessions -and $null -ne $interruptState.arrSessions[0].id) { $interruptState.arrSessions[0].id } else { $interruptState.sessionId }
                Assert-PurviewPasskeyEntraUri (Resolve-PurviewAuthAbsoluteUri -Uri (Add-PurviewUriQueryString -Uri $interruptState.urlLogin -Parameters "sessionid=$([uri]::EscapeDataString($sessionId))"))
            }
            Method = "Get"
        }
    }

    $loopCount = 0
    $lastPageId = $null
    $authFailed = $false
    $applicationConfirmed = $false

    while ($interruptState -and $interruptState.pgid -in $interruptHandlers.Keys) {
        $currentPageId = $interruptState.pgid
        if ($currentPageId -eq 'CmsiInterrupt') {
            if ($applicationConfirmed) { throw 'Entra repeated the application confirmation prompt.' }
            if ($loginState.LoginUrl) {
                Assert-PurviewPasskeyApplicationClient -Page $interruptState -AuthorizationUri $loginState.LoginUrl -ExpectedClientId '80ccca67-54bd-44ab-8625-4b79c4dc7775'
            }
            $applicationConfirmed = $true
        }
        if ($currentPageId -eq $lastPageId -or ++$loopCount -gt 10) {
            $authFailed = $true
            Write-Verbose 'Stopped the authentication interrupt loop.'
            break
        }
        $lastPageId = $currentPageId
        $handler = $interruptHandlers[$currentPageId]
        Write-Verbose "Handling interrupt: $currentPageId"

        $reqParams = @{
            Uri                = if ($handler.Uri -is [scriptblock]) { & $handler.Uri } else { $handler.Uri }
            Method             = $handler.Method
            WebSession         = $session
            AllowHttpErrorResponse = $true
        }
        if ($handler.Body) { $reqParams.Body = & $handler.Body }

        $respFinalize = Invoke-PurviewRedirectCapturingWebRequest @reqParams
        Start-Sleep -Milliseconds 300

        $interruptOutcome = Resolve-PurviewAuthenticationResponse -Response $respFinalize -Session $session
        $interruptState = $interruptOutcome.AuthState
        if (-not $interruptState -or -not $interruptState.pgid) {
            break
        }
    }

    Assert-PurviewAuthenticationComplete -AuthState $interruptState
    if ($authFailed) {
        throw "Authentication failed: stuck in interrupt page loop. Verify credentials and MFA configuration."
    }
    #endregion

    #region Verify and return ESTSAUTH cookie
    $bestCookie = Get-PurviewBestEstsCookieValue -Session $session
    if (-not $bestCookie) {
        throw 'Authentication completed without a supported ESTS authentication cookie.'
    }

    Write-Verbose 'Obtained an ESTS authentication cookie.'
    return New-PurviewEstsAuthenticationResult -WebSession $session -EstsAuthCookieValue $bestCookie
    #endregion
}

