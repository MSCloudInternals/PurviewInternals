function Test-PurviewPasskeyRegularFile {
    param($Item)

    return $Item -is [IO.FileInfo] -and -not ($Item.Attributes -band [IO.FileAttributes]::ReparsePoint) -and
        ($IsWindows -or $Item.UnixStat.ItemType -eq 'File')
}

function Lock-PurviewPasskeyCounter {
    <#
    .SYNOPSIS
        Reserves a signature counter for a tracked local software passkey.

    .DESCRIPTION
        Reads the browser counter beside the credential and reserves the next
        value under an exclusive file lock. The caller releases the lock after
        submitting the assertion. Missing or zero browser counters leave the
        credential counter alone.

    .PARAMETER KeyFilePath
        Path to the local software passkey descriptor.

    .PARAMETER SignCount
        Signature counter supplied by the descriptor.

    .EXAMPLE
        $reservation = Lock-PurviewPasskeyCounter -KeyFilePath $keyFile -SignCount $signCount
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$KeyFilePath,
        [Parameter(Mandatory)][ValidateRange(0, 2147483647)][int]$SignCount
    )

    $keyFile = Get-Item -LiteralPath $KeyFilePath -Force -ErrorAction Stop
    if (-not (Test-PurviewPasskeyRegularFile $keyFile)) {
        throw 'The local passkey descriptor must be a regular file.'
    }
    $counterPath = $keyFile.FullName + '.browser-counter'
    $counter = Get-Item -LiteralPath $counterPath -Force -ErrorAction Ignore
    if ($null -eq $counter) { return }
    if (-not (Test-PurviewPasskeyRegularFile $counter)) {
        throw 'The local passkey counter must be a regular file.'
    }

    if (-not $IsWindows -and (($keyFile.Directory.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        ([IO.File]::GetUnixFileMode($keyFile.DirectoryName) -band [IO.UnixFileMode]'GroupWrite, OtherWrite'))) {
        throw 'The local passkey counter directory cannot be writable by other users.'
    }

    $count = 0
    $counterText = [IO.File]::ReadAllText($counterPath).Trim()
    if ($counterText -cnotmatch '\A[0-9]+\z' -or -not [int]::TryParse($counterText, [Globalization.NumberStyles]::None,
        [Globalization.CultureInfo]::InvariantCulture, [ref]$count)) {
        throw 'The local passkey counter is malformed or out of range.'
    }
    if ($count -eq 0) { return }

    $lockPath = $counterPath + '.lock'
    if (($lockEntry = Get-Item -LiteralPath $lockPath -Force -ErrorAction Ignore) -and
        -not (Test-PurviewPasskeyRegularFile $lockEntry)) {
        throw 'The local passkey counter lock must be a regular file.'
    }

    $privateMode = [IO.UnixFileMode]'UserRead, UserWrite'
    $options = [IO.FileStreamOptions]::new()
    $options.Mode = [IO.FileMode]::OpenOrCreate
    $options.Access = [IO.FileAccess]::Write
    $options.Share = [IO.FileShare]::None
    if (-not $IsWindows) { $options.UnixCreateMode = $privateMode }

    $lock = $null
    $temporary = $null
    $ownsTemporary = $false
    try {
        $lock = [IO.File]::Open($lockPath, $options)
        $counter = Get-Item -LiteralPath $counterPath -Force -ErrorAction Stop
        if (-not (Test-PurviewPasskeyRegularFile $counter)) {
            throw 'The local passkey counter must be a regular file.'
        }

        $observed = 0
        $counterText = [IO.File]::ReadAllText($counterPath).Trim()
        if ($counterText -cnotmatch '\A[0-9]+\z' -or -not [int]::TryParse($counterText,
            [Globalization.NumberStyles]::None, [Globalization.CultureInfo]::InvariantCulture, [ref]$observed)) {
            throw 'The local passkey counter is malformed or out of range.'
        }
        $previous = [Math]::Max($SignCount, [Math]::Max($count, $observed))
        if ($previous -eq [int]::MaxValue) { throw 'The local passkey counter is exhausted.' }
        $next = $previous + 1

        $options.Mode = [IO.FileMode]::CreateNew
        $temporary = $counterPath + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
        $stream = [IO.File]::Open($temporary, $options)
        $ownsTemporary = $true
        try {
            $bytes = [Text.Encoding]::ASCII.GetBytes($next.ToString([Globalization.CultureInfo]::InvariantCulture) + "`n")
            $stream.Write($bytes, 0, $bytes.Length)
            $stream.Flush($true)
        } finally {
            $stream.Dispose()
        }
        [IO.File]::Move($temporary, $counterPath, $true)

        $reservation = [pscustomobject]@{ Count = $next; Lock = $lock }
        $lock = $null
        return $reservation
    } finally {
        if ($lock) { $lock.Dispose() }
        if ($ownsTemporary -and [IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) }
    }
}

function Assert-PurviewPasskeyEntraUri {
    param($Uri)

    $parsed = $null
    if (-not [uri]::TryCreate([string]$Uri, [UriKind]::Absolute, [ref]$parsed) -or
        $parsed.Scheme -cne 'https' -or $parsed.Port -ne 443 -or $parsed.UserInfo -or
        $parsed.Host -notin @('login.microsoftonline.com', 'login.microsoft.com', 'login.windows.net')) {
        throw 'Untrusted Entra passkey request URL.'
    }
    return $parsed
}

function Invoke-PurviewPasskeyLoginRequest {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)][string]$Uri,
        [Parameter(Mandatory)]$Session,
        [ValidateSet('Get', 'Post')][string]$Method = 'Get',
        [System.Collections.IDictionary]$Body,
        [switch]$AllowNoSession,
        [uri]$NativeCallback
    )

    $current = Assert-PurviewPasskeyEntraUri $Uri
    for ($redirects = 0; $redirects -le 10; $redirects++) {
        try {
            $response = Invoke-PurviewRedirectCapturingWebRequest -Uri $current.AbsoluteUri -Method $Method -Session $Session -Body $Body -AllowHttpErrorResponse
            $status = $response.StatusCode
            if (($status -isnot [int] -and $status -isnot [System.Net.HttpStatusCode]) -or
                [int]$status -lt 200 -or [int]$status -ge 600) {
                throw 'Unsuccessful response.'
            }
        } catch {
            $global:Error.Remove($_)
            throw 'Entra passkey request failed; details suppressed.'
        }

        if ([int]$status -lt 300 -or [int]$status -ge 400) {
            $state = Read-PurviewPasskeyAssertionResponse -Response $response -AllowNoSession:$AllowNoSession
            if ([int]$status -ge 400) { throw 'Entra passkey request returned an unsuccessful response.' }
            return @{ State = $state; Completed = $false }
        }
        if ($status -notin @(301, 302, 303, 307, 308)) { throw 'Unexpected Entra passkey redirect status.' }
        if ($status -in @(307, 308) -and $Method -eq 'Post') { throw 'Entra passkey request refused a POST-preserving redirect.' }
        if ($redirects -eq 10) { throw 'Entra passkey request exceeded the redirect limit.' }

        $locations = @($response.Headers.Location)
        if ($locations.Count -ne 1 -or ($locations[0] -isnot [string] -and $locations[0] -isnot [uri]) -or
            [string]::IsNullOrWhiteSpace([string]$locations[0])) {
            throw 'Invalid Entra passkey redirect.'
        }
        try {
            $next = [uri]::new($current, [string]$locations[0])
        } catch {
            $global:Error.Remove($_)
            throw 'Invalid Entra passkey redirect.'
        }

        # A successful native callback is terminal. It is never sent as a web request.
        if ($NativeCallback -and $current.Host -eq 'login.microsoftonline.com' -and
            $next.GetLeftPart([UriPartial]::Path) -ceq $NativeCallback.AbsoluteUri) {
            $query = ConvertFrom-PurviewAuthQueryString -Query $next.Query
            $codes = @($query.GetValues('code'))
            if ($next.UserInfo -or $next.Fragment -or $codes.Count -ne 1 -or [string]::IsNullOrWhiteSpace($codes[0]) -or
                @($query.AllKeys | Where-Object { $_ -like 'error*' }).Count -gt 0) {
                throw 'Invalid Entra passkey completion callback.'
            }
            return @{State = @{}; Completed = $true}
        }

        $current = Assert-PurviewPasskeyEntraUri $next.AbsoluteUri
        $Method = 'Get'
        $Body = $null
    }
}

function Assert-PurviewPasskeyApplicationClient {
    param($Page, [uri]$AuthorizationUri, [guid]$ExpectedClientId)

    $query = ConvertFrom-PurviewAuthQueryString -Query $AuthorizationUri.Query
    $clients = @($query.GetValues('client_id'))
    $client = [guid]::Empty
    if ($clients.Count -ne 1 -or -not [guid]::TryParse($clients[0], [ref]$client) -or $client -ne $ExpectedClientId) {
        throw 'Application confirmation requires the expected Entra public client.'
    }
    foreach ($name in 'appId', 'clientId', 'client_id', 'applicationId', 'sClientId') {
        $entry = if ($Page -is [System.Collections.IDictionary]) {
            if ($Page.Contains($name)) { @{ Value = $Page[$name] } }
        } else { $Page.PSObject.Properties[$name] }
        if (-not $entry) { continue }
        $value = $entry.Value
        if ($value -isnot [string] -or -not [guid]::TryParse($value, [ref]$client) -or $client -ne $ExpectedClientId) {
            throw 'Application confirmation returned a conflicting or invalid client identifier.'
        }
    }
}

function Assert-PurviewUniquePasskeyJsonProperty {
    param([System.Text.Json.JsonElement]$Element)

    if ($Element.ValueKind -eq 'Object') {
        $names = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($property in $Element.EnumerateObject()) {
            if (-not $names.Add($property.Name)) { throw 'Ambiguous Entra configuration fields.' }
            Assert-PurviewUniquePasskeyJsonProperty -Element $property.Value
        }
    }
    elseif ($Element.ValueKind -eq 'Array') {
        foreach ($item in $Element.EnumerateArray()) { Assert-PurviewUniquePasskeyJsonProperty -Element $item }
    }
}

function Read-PurviewPasskeyAssertionResponse {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param($Response, [switch]$AllowNoSession)
    if ($null -eq $Response -or $Response.Content -isnot [string]) { throw 'Entra login returned an invalid response.' }
    $content = $Response.Content
    if ($content.Length -gt 2097152) { throw 'Entra login returned an oversized response.' }
    $json = Get-PurviewEntraConfigurationJson -Content $content -AllowJsonObject
    $document = $null
    try {
        $document = [System.Text.Json.JsonDocument]::Parse($json)
        if ($document.RootElement.ValueKind -ne [System.Text.Json.JsonValueKind]::Object) {
            throw 'Invalid Entra configuration object.'
        }
        Assert-PurviewUniquePasskeyJsonProperty -Element $document.RootElement
        $decoded = ConvertFrom-Json -InputObject $json -AsHashtable -NoEnumerate -ErrorAction Stop
    } catch {
        $global:Error.Remove($_)
        throw 'Entra login returned malformed configuration JSON or ambiguous configuration fields.'
    } finally {
        if ($null -ne $document) { $document.Dispose() }
    }
    $state = @{}
    foreach ($name in $decoded.Keys) { $state[$name] = $decoded[$name] }
    if ($state.Contains('pgid') -and ($state.pgid -isnot [string] -or [string]::IsNullOrWhiteSpace($state.pgid))) {
        throw 'Entra login returned an invalid page identifier.'
    }
    # A signed-out start may still offer the requested user's FIDO challenge.
    $noSession = $AllowNoSession -and $state.pgid -ceq 'ConvergedSignIn' -and [string]$state.sErrorCode -ceq '50058' -and
        $state.oGetCredTypeResult.Credentials.HasFido -eq $true -and
        -not [string]::IsNullOrWhiteSpace($state.sFidoChallenge) -and
        -not [string]::IsNullOrWhiteSpace($state.sFT) -and -not [string]::IsNullOrWhiteSpace($state.sCtx)
    foreach ($name in 'sErrorCode', 'iErrorCode', 'errorCode', 'error', 'sErrTxt', 'strServiceExceptionMessage') {
        if ($name -eq 'sErrorCode' -and $noSession) { continue }
        $value = $state[$name]
        if ($null -eq $value -or ($value -is [string] -and $value -in '', '0')) { continue }
        if ($name -in 'sErrorCode', 'iErrorCode', 'errorCode', 'error' -and
            (($value -is [int] -or $value -is [long]) -and $value -eq 0)) { continue }
        if ($name -in 'sErrorCode', 'iErrorCode', 'errorCode', 'error' -and ($value -is [string] -or $value -is [long] -or $value -is [int]) -and
            [string]$value -cmatch '\A(?:AADSTS)?([0-9]{5,8})\z') {
            throw "Entra login was denied (AADSTS$($Matches[1])); details suppressed."
        }
        if ($value -is [string] -and $value -cmatch '\bAADSTS[0-9]{5,8}\b') {
            throw "Entra login was denied ($($Matches[0])); details suppressed."
        }
        throw 'Entra login was denied; details suppressed.'
    }
    return $state
}

function Invoke-PurviewPasskeyAuthentication {
    <#
    .SYNOPSIS
        Authenticates with a software passkey and returns an authenticated portal session.

    .DESCRIPTION
        Loads a WebAuthn passkey from a JSON credential file, starts the sign-in flow from
        the Microsoft Purview portal login bootstrap, completes the native Microsoft Entra
        ID FIDO sign-in sequence over HTTPS, and returns an authenticated web session for
        purview.microsoft.com.

        Local passkeys contain a privateKey value directly in the JSON credential file.
        Azure Key Vault-backed passkeys contain a keyVault object that references the signing
        key while keeping the private key material out of the credential file.

    .PARAMETER KeyFilePath
        Path to the passkey JSON file. The file must contain credentialId, userHandle,
        and username properties plus either privateKey or keyVault. relyingParty and url
        default to login.microsoft.com when omitted.

    .PARAMETER KeyVaultTenantId
        Optional Entra tenant ID used when acquiring a Key Vault access token through the
        Az module or Azure CLI.

    .PARAMETER KeyVaultClientId
        Optional client ID of a user-assigned managed identity used when acquiring a Key Vault
        access token from IMDS.

    .PARAMETER KeyVaultApiVersion
        Azure Key Vault REST API version used for the Sign operation. Defaults to 7.4.

    .PARAMETER UserAgent
        User-Agent string used for the authentication flow.

    .EXAMPLE
        Invoke-PurviewPasskeyAuthentication -KeyFilePath '.\admin.passkey'

        Authenticates with a local software passkey file and returns an authenticated
        web session for the Microsoft Purview portal.

    .EXAMPLE
        Invoke-PurviewPasskeyAuthentication -KeyFilePath '.\admin-kv.passkey' -KeyVaultTenantId '8612f621-73ca-4c12-973c-0da732bc44c2'

        Authenticates with an Azure Key Vault-backed passkey file and returns an authenticated
        web session for the Microsoft Purview portal.

    .OUTPUTS
        Microsoft.PowerShell.Commands.WebRequestSession
        Returns an authenticated web session for the Microsoft Purview portal.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$KeyFilePath,

        [string]$KeyVaultTenantId,

        [string]$KeyVaultClientId,

        [string]$KeyVaultApiVersion = '7.4',

        [string]$TenantId,

        [string]$UserAgent = (Get-PurviewDefaultUserAgent)
    )

    process {
        function ConvertFrom-Base64UrlString {
            param (
                [Parameter(Mandatory)]
                [string]$Value
            )

            $normalized = $Value.Replace('-', '+').Replace('_', '/')
            $paddingLength = (4 - ($normalized.Length % 4)) % 4
            if ($paddingLength -gt 0) {
                $normalized += ('=' * $paddingLength)
            }

            [Convert]::FromBase64String($normalized)
        }

        function ConvertTo-Base64UrlString {
            param (
                [Parameter(Mandatory)]
                [byte[]]$Bytes
            )

            [Convert]::ToBase64String($Bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_')
        }

        function ConvertFrom-UuidToBase64UrlString {
            param (
                [Parameter(Mandatory)]
                [string]$Value
            )

            if ($Value -notmatch '(?i)^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$') {
                return $Value
            }

            $hexString = $Value.Replace('-', '')
            $rawBytes = [byte[]]::new($hexString.Length / 2)
            for ($index = 0; $index -lt $hexString.Length; $index += 2) {
                $rawBytes[$index / 2] = [Convert]::ToByte($hexString.Substring($index, 2), 16)
            }

            ConvertTo-Base64UrlString -Bytes $rawBytes
        }

        function ConvertTo-PemPrivateKey {
            param (
                [Parameter(Mandatory)]
                [string]$PrivateKey
            )

            if ($PrivateKey.Trim() -match '^-----BEGIN PRIVATE KEY-----') {
                return $PrivateKey
            }

            $cleanKey = $PrivateKey.Trim() -replace "`r|`n|\s", ''
            $cleanKey = $cleanKey -replace '-', '+' -replace '_', '/'
            $paddingLength = (4 - ($cleanKey.Length % 4)) % 4
            if ($paddingLength -gt 0) {
                $cleanKey += ('=' * $paddingLength)
            }

            $wrappedKey = ''
            for ($index = 0; $index -lt $cleanKey.Length; $index += 64) {
                if (($index + 64) -lt $cleanKey.Length) {
                    $wrappedKey += $cleanKey.Substring($index, 64) + "`n"
                }
                else {
                    $wrappedKey += $cleanKey.Substring($index)
                }
            }

            "-----BEGIN PRIVATE KEY-----`n$wrappedKey`n-----END PRIVATE KEY-----"
        }

        function ConvertFrom-IeeeToDerSignature {
            param (
                [Parameter(Mandatory)]
                [byte[]]$IeeeSignature
            )

            if ($IeeeSignature.Length -ne 64) {
                throw "Invalid IEEE P1363 signature length: $($IeeeSignature.Length). Expected 64 bytes for ES256."
            }

            $r = $IeeeSignature[0..31]
            $s = $IeeeSignature[32..63]
            while ($r.Length -gt 1 -and $r[0] -eq 0) {
                $r = $r[1..($r.Length - 1)]
            }
            while ($s.Length -gt 1 -and $s[0] -eq 0) {
                $s = $s[1..($s.Length - 1)]
            }
            if ($r[0] -ge 0x80) {
                $r = @(0) + $r
            }
            if ($s[0] -ge 0x80) {
                $s = @(0) + $s
            }

            [byte[]](@(0x30, ($r.Length + $s.Length + 4), 0x02, $r.Length) + $r + @(0x02, $s.Length) + $s)
        }

        function Get-Sha256Hash {
            param (
                [Parameter(Mandatory)]
                [byte[]]$Bytes
            )

            $sha256 = [System.Security.Cryptography.SHA256]::Create()
            try {
                $sha256.ComputeHash($Bytes)
            }
            finally {
                $sha256.Dispose()
            }
        }

        function Get-AuthenticatorData {
            param (
                [Parameter(Mandatory)]
                [string]$RpId,

                [int]$SignatureCounter = 0
            )

            $rpIdHash = Get-Sha256Hash -Bytes ([System.Text.Encoding]::UTF8.GetBytes($RpId))
            $authenticatorData = [byte[]]::new(37)
            [System.Array]::Copy($rpIdHash, 0, $authenticatorData, 0, $rpIdHash.Length)
            $authenticatorData[32] = 0x05
            $counterBytes = [BitConverter]::GetBytes([uint32]$SignatureCounter)
            if ([BitConverter]::IsLittleEndian) {
                [Array]::Reverse($counterBytes)
            }

            [System.Array]::Copy($counterBytes, 0, $authenticatorData, 33, $counterBytes.Length)
            $authenticatorData
        }

        function ConvertTo-PlainTextString {
            param (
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

        function Resolve-KeyVaultKeyReference {
            param (
                [Parameter(Mandatory)]
                [pscustomobject]$KeyVault
            )

            $vaultName = if ($KeyVault.PSObject.Properties['vaultName']) { [string]$KeyVault.vaultName } else { $null }
            $keyName = if ($KeyVault.PSObject.Properties['keyName']) { [string]$KeyVault.keyName } else { $null }
            $keyVersion = if ($KeyVault.PSObject.Properties['keyVersion']) { [string]$KeyVault.keyVersion } else { $null }
            $keyId = if ($KeyVault.PSObject.Properties['keyId']) { [string]$KeyVault.keyId } else { $null }
            $keyUri = $null

            if ($keyId) {
                try {
                    $keyIdUri = [uri]$keyId
                    $keyUri = $keyIdUri.GetLeftPart([System.UriPartial]::Path).TrimEnd('/')
                    if (-not $vaultName) {
                        $vaultName = ($keyIdUri.Host -split '\.')[0]
                    }
                    $pathSegments = $keyIdUri.AbsolutePath.Trim('/') -split '/'
                    if ($pathSegments.Length -ge 2 -and $pathSegments[0] -eq 'keys') {
                        if (-not $keyName) {
                            $keyName = $pathSegments[1]
                        }
                        if (-not $keyVersion -and $pathSegments.Length -ge 3) {
                            $keyVersion = $pathSegments[2]
                        }
                    }
                }
                catch {
                    $global:Error.Remove($_)
                    throw 'The keyVault.keyId value is not a valid URI.'
                }
            }

            if (-not $vaultName -or -not $keyName) {
                throw "The passkey file must include keyVault.vaultName and keyVault.keyName, or a parseable keyVault.keyId value."
            }

            if (-not $keyUri) {
                $keyUri = "https://$vaultName.vault.azure.net/keys/$keyName"
                if ($keyVersion) {
                    $keyUri += "/$keyVersion"
                }
            }

            $verifiedKeyUri = $null
            if (-not [uri]::TryCreate($keyUri, [UriKind]::Absolute, [ref]$verifiedKeyUri) -or
                $verifiedKeyUri.Scheme -ne 'https' -or $verifiedKeyUri.Port -ne 443 -or $verifiedKeyUri.UserInfo -or
                $verifiedKeyUri.Host -notmatch '\A[a-z0-9-]+\.vault\.azure\.net\z' -or
                $verifiedKeyUri.AbsolutePath -notmatch '\A/keys/[a-z0-9-]+(?:/[a-z0-9-]+)?\z') {
                throw 'The software passkey key reference must point to an Azure Key Vault HTTPS key.'
            }

            [pscustomobject]@{
                vaultName  = $vaultName
                keyName    = $keyName
                keyVersion = $keyVersion
                keyId      = $keyId
                keyUri     = $keyUri
            }
        }

        function Get-KeyVaultAccessToken {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '')]
            param (
                [string]$TenantId,

                [string]$ClientId
            )

            $resource = 'https://vault.azure.net'

            if (Get-Command Get-AzAccessToken -ErrorAction Ignore) {
                try {
                    $azParams = @{ ResourceUrl = $resource }
                    if ($TenantId) {
                        $azParams.TenantId = $TenantId
                    }

                    $azToken = Get-AzAccessToken -Debug:$false -Verbose:$false @azParams -ErrorAction Stop
                    if ($azToken.Token -is [System.Security.SecureString]) {
                        return ConvertTo-PlainTextString -SecureString $azToken.Token
                    }

                    return [string]$azToken.Token
                }
                catch {
                    $global:Error.Remove($_)
                    Write-Verbose "Az module token acquisition failed: $(Get-PurviewSafeFailureDetail -ErrorRecord $_)"
                }
            }

            if (Get-Command az -ErrorAction Ignore) {
                try {
                    $azCliArgs = @('account', 'get-access-token', '--resource', $resource, '--output', 'json')
                    if ($TenantId) {
                        $azCliArgs += @('--tenant', $TenantId)
                    }

                    $azCliOutput = & az @azCliArgs 2>&1
                    if ($LASTEXITCODE -eq 0) {
                        return ((($azCliOutput | Out-String) | ConvertFrom-Json).accessToken)
                    }

                    Write-Verbose "Azure CLI token acquisition failed (exit code $LASTEXITCODE)."
                }
                catch {
                    $global:Error.Remove($_)
                    Write-Verbose "Azure CLI token acquisition failed: $(Get-PurviewSafeFailureDetail -ErrorRecord $_)"
                }
            }

            try {
                $imdsUri = 'http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=' + [uri]::EscapeDataString($resource)
                if ($ClientId) {
                    $imdsUri += '&client_id=' + [uri]::EscapeDataString($ClientId)
                }

                return (Invoke-PurviewAuthRestMethod -Uri $imdsUri -Headers @{ Metadata = 'true' } -TimeoutSec 3).access_token
            }
            catch {
                Write-Verbose "IMDS token acquisition failed: $(Get-PurviewSafeFailureDetail -ErrorRecord $_)"
            }

            throw @"
Could not obtain an Azure Key Vault access token. Ensure one of the following:
  * Run Connect-AzAccount before calling this cmdlet
  * Sign in with Azure CLI: az login
  * Run this cmdlet from an Azure resource with a managed identity assigned
  * Provide -KeyVaultClientId for a user-assigned managed identity when using IMDS
"@
        }

        function Get-AssertionPayload {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Private helper that builds a WebAuthn assertion payload from in-memory signing material.')]
            param (
                [Parameter(Mandatory)]
                [pscustomobject]$PasskeyCredential,

                [Parameter(Mandatory)]
                [string]$Challenge,

                [int]$SignatureCounter = 0,

                [string]$PrivateKeyPem,

                [pscustomobject]$KeyVaultInfo,

                [string]$KeyVaultToken,

                [string]$KeyVaultApiVersion = '7.4'
            )

            $challengeBytes = [System.Text.Encoding]::UTF8.GetBytes($Challenge)
            $clientData = [ordered]@{
                type        = 'webauthn.get'
                challenge   = ConvertTo-Base64UrlString -Bytes $challengeBytes
                origin      = $PasskeyCredential.origin.TrimEnd('/')
                crossOrigin = $false
            } | ConvertTo-Json -Compress

            $clientDataBytes = [System.Text.Encoding]::UTF8.GetBytes($clientData)
            $clientDataHash = Get-Sha256Hash -Bytes $clientDataBytes
            $authenticatorData = Get-AuthenticatorData -RpId $PasskeyCredential.relyingParty -SignatureCounter $SignatureCounter
            $signedBytes = [byte[]]::new($authenticatorData.Length + $clientDataHash.Length)
            [System.Array]::Copy($authenticatorData, 0, $signedBytes, 0, $authenticatorData.Length)
            [System.Array]::Copy($clientDataHash, 0, $signedBytes, $authenticatorData.Length, $clientDataHash.Length)

            $signedHash = Get-Sha256Hash -Bytes $signedBytes
            if ($KeyVaultInfo -and $KeyVaultToken) {
                $signUri = "$($KeyVaultInfo.keyUri)/sign?api-version=$KeyVaultApiVersion"
                $requestHeaders = @{ Authorization = "Bearer $KeyVaultToken"; 'Content-Type' = 'application/json' }
                $requestBody = @{ alg = 'ES256'; value = (ConvertTo-Base64UrlString -Bytes $signedHash) } | ConvertTo-Json -Compress

                $signature = $null
                $retryDelayMilliseconds = 1000
                for ($attempt = 1; $attempt -le 3; $attempt++) {
                    try {
                        $signResult = Invoke-PurviewAuthRestMethod -Uri $signUri -Method Post -Headers $requestHeaders -Body $requestBody
                        if (-not $signResult.value) {
                            throw 'Azure Key Vault returned an empty signature value.'
                        }

                        $signature = ConvertFrom-IeeeToDerSignature -IeeeSignature (ConvertFrom-Base64UrlString -Value $signResult.value)
                        break
                    }
                    catch {
                        if ($attempt -ge 3) {
                            throw "Azure Key Vault signing failed: $(Get-PurviewSafeFailureDetail -ErrorRecord $_)"
                        }

                        Start-Sleep -Milliseconds $retryDelayMilliseconds
                        $retryDelayMilliseconds *= 2
                    }
                }
            }
            else {
                $ecdsa = [System.Security.Cryptography.ECDsa]::Create()
                try {
                    $ecdsa.ImportFromPem($PrivateKeyPem)
                    try {
                        $signature = $ecdsa.SignHash($signedHash, [System.Security.Cryptography.DSASignatureFormat]::Rfc3279DerSequence)
                    }
                    catch {
                        $signature = ConvertFrom-IeeeToDerSignature -IeeeSignature ($ecdsa.SignHash($signedHash))
                    }
                }
                finally {
                    $ecdsa.Dispose()
                }
            }

            [ordered]@{
                id                = $PasskeyCredential.credentialId
                clientDataJSON    = ConvertTo-Base64UrlString -Bytes $clientDataBytes
                authenticatorData = ConvertTo-Base64UrlString -Bytes $authenticatorData
                signature         = ConvertTo-Base64UrlString -Bytes $signature
                userHandle        = if ($PasskeyCredential.userHandle) { $PasskeyCredential.userHandle } else { '' }
            } | ConvertTo-Json -Compress
        }

        $keyFile = Get-Item -LiteralPath $KeyFilePath -Force -ErrorAction Ignore
        if (-not (Test-PurviewPasskeyRegularFile $keyFile)) {
            throw 'The software passkey descriptor must be a regular file.'
        }
        $resolvedKeyFilePath = $keyFile.FullName

        try {
            $credential = [IO.File]::ReadAllText($resolvedKeyFilePath) | ConvertFrom-Json -Depth 8 -ErrorAction Stop
        }
        catch {
            $global:Error.Remove($_)
            throw "The passkey file '$resolvedKeyFilePath' does not contain valid JSON."
        }

        $targetUser = if ($credential.PSObject.Properties.Name -contains 'username' -and $credential.username) {
            [string]$credential.username
        }
        elseif ($credential.PSObject.Properties.Name -contains 'userName' -and $credential.userName) {
            [string]$credential.userName
        }
        else {
            $null
        }
        if (-not $targetUser) {
            throw "The passkey file must include a username or userName value."
        }

        $rpId = if ($credential.PSObject.Properties.Name -contains 'relyingParty' -and $credential.relyingParty) {
            [string]$credential.relyingParty
        }
        elseif ($credential.PSObject.Properties.Name -contains 'rpId' -and $credential.rpId) {
            [string]$credential.rpId
        }
        else {
            'login.microsoft.com'
        }

        $rawUrl = if ($credential.PSObject.Properties.Name -contains 'url' -and $credential.url) {
            [string]$credential.url
        }
        else {
            "https://$rpId"
        }

        try {
            $originUri = [uri]$rawUrl
        }
        catch {
            throw 'The passkey file contains an invalid URL.'
        }
        $origin = $originUri.GetLeftPart([System.UriPartial]::Authority)

        $userHandle = if ($credential.PSObject.Properties.Name -contains 'userHandle' -and $credential.userHandle) {
            ([string]$credential.userHandle).TrimEnd('=') -replace '\+', '-' -replace '/', '_'
        }
        else {
            $null
        }
        if (-not $userHandle) {
            throw "The passkey file must include a userHandle value."
        }

        $credentialIdSource = if ($credential.PSObject.Properties.Name -contains 'credentialId' -and $credential.credentialId) {
            [string]$credential.credentialId
        }
        elseif ($credential.PSObject.Properties.Name -contains 'methodId' -and $credential.methodId) {
            [string]$credential.methodId
        }
        else {
            $null
        }
        if (-not $credentialIdSource) {
            throw "The passkey file must include a credentialId or methodId value."
        }

        $credentialId = ConvertFrom-UuidToBase64UrlString -Value $credentialIdSource
        $credentialId = ($credentialId.TrimEnd('=') -replace '\+', '-' -replace '/', '_')

        $useKeyVault = ($credential.PSObject.Properties.Name -contains 'keyVault') -and ($null -ne $credential.keyVault)
        $keyVaultInfo = $null
        $keyVaultToken = $null
        $privateKeyPem = $null

        if ($useKeyVault) {
            $keyVaultInfo = Resolve-KeyVaultKeyReference -KeyVault $credential.keyVault
            $keyVaultToken = Get-KeyVaultAccessToken -TenantId $KeyVaultTenantId -ClientId $KeyVaultClientId
        }
        else {
            $privateKeySource = if ($credential.PSObject.Properties.Name -contains 'privateKey' -and $credential.privateKey) {
                [string]$credential.privateKey
            }
            elseif ($credential.PSObject.Properties.Name -contains 'keyValue' -and $credential.keyValue) {
                [string]$credential.keyValue
            }
            else {
                $null
            }

            if (-not $privateKeySource) {
                throw "The passkey file must include either privateKey/keyValue or a keyVault definition."
            }

            try {
                $privateKeyPem = ConvertTo-PemPrivateKey -PrivateKey $privateKeySource
            }
            catch {
                $global:Error.Remove($_)
                throw 'Failed to parse the local private key from the passkey file.'
            }
        }

        $passkeyCredential = [pscustomobject]@{
            credentialId = $credentialId
            relyingParty = $rpId
            origin       = $origin
            userHandle   = $userHandle
            username     = $targetUser
        }

        $expectedClientId = [guid]'04b07795-8ddb-461a-bbee-02f9e1bf7b46'
        $callback = 'msauth.com.msauth.unsignedapp://auth'
        $authorityTenant = if ($TenantId) { [uri]::EscapeDataString($TenantId) } else { 'organizations' }
        $authUrl = "https://login.microsoftonline.com/$authorityTenant/oauth2/v2.0/authorize" +
                   "?response_type=code" +
                   "&redirect_uri=$callback" +
                   "&scope=https://graph.microsoft.com/.default" +
                   "&client_id=04b07795-8ddb-461a-bbee-02f9e1bf7b46" +
                   "&sso_reload=true" +
                   "&login_hint=$([uri]::EscapeDataString($targetUser))"

        $session = New-Object Microsoft.PowerShell.Commands.WebRequestSession
        $session.UserAgent = $UserAgent

        Write-Verbose 'Initiating Entra authentication flow'
        $sessionInfo = (Invoke-PurviewPasskeyLoginRequest -Uri $authUrl -Session $session -AllowNoSession).State
        if ($sessionInfo.pgid -and $sessionInfo.pgid -cne 'ConvergedSignIn') {
            throw 'Entra login start requires an unsupported interaction.'
        }
        if ($sessionInfo.oGetCredTypeResult.Credentials.HasFido -ne $true -or
            $sessionInfo.sFidoChallenge -isnot [string] -or [string]::IsNullOrWhiteSpace($sessionInfo.sFidoChallenge)) {
            throw 'Entra login did not offer a FIDO2 challenge.'
        }

        Write-Verbose "Submitting pre-verification request..."
        $credentialsJson = $sessionInfo.oGetCredTypeResult.Credentials.FidoParams.AllowList -join ','
        $verifyUrl = "https://login.microsoft.com/common/fido/get?uiflavor=Web"
        $bodyVerify = @{
            allowedIdentities = 2
            canary            = $sessionInfo.sFT
            ServerChallenge   = $sessionInfo.sFT
            postBackUrl       = $sessionInfo.urlPost
            postBackUrlAad    = $sessionInfo.urlPostAad
            postBackUrlMsa    = $sessionInfo.urlPostMsa
            cancelUrl         = $sessionInfo.urlRefresh
            resumeUrl         = $sessionInfo.urlResume
            correlationId     = $sessionInfo.correlationId
            credentialsJson   = $credentialsJson
            ctx               = $sessionInfo.sCtx
            username          = $targetUser
            loginCanary       = $sessionInfo.canary
        }
        $responseInfo = (Invoke-PurviewPasskeyLoginRequest -Uri $verifyUrl -Method Post -Body $bodyVerify -Session $session).State
        # The FIDO endpoint can label a ready-to-submit assertion as ConvergedSignIn.
        # Only this pre-verification stage accepts that page with complete assertion inputs.
        if ($responseInfo.pgid -and $responseInfo.pgid -cne 'ConvergedSignIn') {
            throw 'Entra passkey pre-verification requires an unsupported interaction.'
        }
        foreach ($name in 'sCrossDomainCanary', 'sessionId', 'sCtx', 'canary', 'sFT') {
            if ($responseInfo[$name] -isnot [string] -or [string]::IsNullOrWhiteSpace($responseInfo[$name])) {
                throw 'Entra passkey pre-verification returned incomplete or invalid assertion inputs.'
            }
        }

        $allowList = @($responseInfo.arrFidoAllowList)
        if (-not $responseInfo.arrFidoAllowList) {
            $allowList = @($sessionInfo.oGetCredTypeResult.Credentials.FidoParams.AllowList)
        }
        $credentialIdBase64 = [Convert]::ToBase64String((ConvertFrom-Base64UrlString -Value $credentialId))
        if (($allowList | Where-Object { $_ }) -and $credentialId -cnotin $allowList -and $credentialIdBase64 -cnotin $allowList) {
            throw 'The supplied software passkey is not present in the Entra FIDO allow list.'
        }

        $signatureCounter = 0
        if ($credential.PSObject.Properties['signatureCounter']) {
            $signatureCounter = [int]$credential.signatureCounter
        }
        elseif ($credential.PSObject.Properties['signCount']) {
            $signatureCounter = [int]$credential.signCount
        }
        elseif ($credential.PSObject.Properties['counter']) {
            $signatureCounter = [int]$credential.counter
        }

        $reservation = $null
        try {
            if (-not $useKeyVault) {
                $reservation = Lock-PurviewPasskeyCounter -KeyFilePath $resolvedKeyFilePath -SignCount $signatureCounter
                if ($reservation) { $signatureCounter = $reservation.Count }
            }
            $assertionParams = @{
                PasskeyCredential = $passkeyCredential
                Challenge         = $(if ($responseInfo.sFidoChallenge) { $responseInfo.sFidoChallenge } else { $sessionInfo.sFidoChallenge })
                SignatureCounter  = $signatureCounter
                KeyVaultApiVersion = $KeyVaultApiVersion
            }
            if ($useKeyVault) {
                $assertionParams.KeyVaultInfo = $keyVaultInfo
                $assertionParams.KeyVaultToken = $keyVaultToken
            }
            else {
                $assertionParams.PrivateKeyPem = $privateKeyPem
            }

            try { $assertion = Get-AssertionPayload @assertionParams }
            catch {
                $global:Error.Remove($_)
                throw 'Software passkey assertion generation failed. Details suppressed.'
            }
            $loginUri = "https://login.microsoftonline.com/common/login"
            $payload = @{
                type         = 23
                ps           = 23
                assertion    = $assertion
                lmcCanary    = $responseInfo.sCrossDomainCanary
                hpgrequestid = $responseInfo.sessionId
                ctx          = $responseInfo.sCtx
                canary       = $responseInfo.canary
                flowToken    = $responseInfo.sFT
            }

            Write-Verbose 'Submitting passkey assertion'
            $result = Invoke-PurviewPasskeyLoginRequest -Uri $loginUri -Method Post -Body $payload -Session $session -NativeCallback $callback
            $page = $result.State
            if ($useKeyVault) { Start-Sleep -Milliseconds 500 }

            if (-not $result.Completed -and -not $page.pgid) {
                # Reload follows an assertion response without an error or pending interaction.
                if (-not $sessionInfo.oGetCredTypeResult.FlowToken) { throw 'Entra did not return an SSO reload token.' }
                $payload.flowToken = $sessionInfo.oGetCredTypeResult.FlowToken
                Write-Verbose 'Submitting SSO reload'
                $page = (Invoke-PurviewPasskeyLoginRequest -Uri "${loginUri}?sso_reload=true" -Method Post -Body $payload -Session $session -NativeCallback $callback).State
                if ($useKeyVault) { Start-Sleep -Milliseconds 500 }
            }
        } finally {
            if ($reservation) { $reservation.Lock.Dispose() }
        }

        #region Handle Entra continuation pages
        $lastPageId = $null
        $applicationConfirmed = $false
        for ($interrupts = 0; $page.pgid; $interrupts++) {
            if ($page.pgid -ceq 'CmsiInterrupt') {
                if ($applicationConfirmed) { throw 'Application confirmation was already submitted.' }
                Assert-PurviewPasskeyApplicationClient -Page $page -AuthorizationUri $authUrl -ExpectedClientId $expectedClientId
            }
            if ($interrupts -ge 10 -or $page.pgid -ceq $lastPageId) { throw 'Entra passkey continuation did not complete.' }
            $lastPageId = $page.pgid
            $method = 'Get'
            $body = $null
            switch -CaseSensitive ($page.pgid) {
                { $_ -cin @('CmsiInterrupt', 'KmsiInterrupt') } {
                    foreach ($name in 'canary', 'sFT', 'correlationId', 'sCtx') {
                        if ($page[$name] -isnot [string] -or [string]::IsNullOrWhiteSpace($page[$name])) {
                            throw 'Entra passkey continuation state is missing or malformed.'
                        }
                    }
                    $method = 'Post'
                    $body = @{canary=$page.canary; flowToken=$page.sFT; hpgrequestid=$page.correlationId; ctx=$page.sCtx}
                    if ($page.pgid -ceq 'CmsiInterrupt') {
                        $uri = 'https://login.microsoftonline.com/appverify'
                        $body.ContinueAuth = 'true'
                        $body.iscsrfspeedbump = 'false'
                        $body.i19 = Get-Random -Minimum 1000 -Maximum 9999
                        $applicationConfirmed = $true
                    } else {
                        $uri = 'https://login.microsoftonline.com/kmsi'
                        $body.LoginOptions = 1
                        $body.type = 28
                        $body.i19 = 4130
                    }
                }
                'ConvergedSignIn' {
                    $sessionId = if ($page.arrSessions -and $page.arrSessions[0].id) { $page.arrSessions[0].id } else { $page.sessionId }
                    if ($page.urlLogin -isnot [string] -or [string]::IsNullOrWhiteSpace($page.urlLogin) -or
                        $sessionId -isnot [string] -or [string]::IsNullOrWhiteSpace($sessionId)) {
                        throw 'Entra session continuation state is missing or malformed.'
                    }
                    try {
                        $target = [uri]::new([uri]'https://login.microsoftonline.com/', $page.urlLogin)
                    } catch {
                        $global:Error.Remove($_)
                        throw 'Invalid Entra session continuation URL.'
                    }
                    $null = Assert-PurviewPasskeyEntraUri $target.AbsoluteUri
                    if ($target.Host -ne 'login.microsoftonline.com' -or $target.Fragment) { throw 'Untrusted Entra session continuation URL.' }
                    $builder = [UriBuilder]::new($target)
                    $query = ConvertFrom-PurviewAuthQueryString -Query $builder.Query
                    $query.Set('sessionid', $sessionId)
                    $queryParts = foreach ($name in $query.AllKeys) {
                        if ($null -eq $name) { $name = [NullString]::Value }
                        foreach ($value in $query.GetValues($name)) {
                            $encodedValue = [uri]::EscapeDataString($value)
                            if ($name -is [NullString]) { $encodedValue }
                            else { "$([uri]::EscapeDataString($name))=$encodedValue" }
                        }
                    }
                    $builder.Query = $queryParts -join '&'
                    $uri = $builder.Uri.AbsoluteUri
                }
                default { throw 'Entra login requires an unsupported pending interaction.' }
            }
            Write-Verbose "Handling interrupt: $($page.pgid)"
            $page = (Invoke-PurviewPasskeyLoginRequest -Uri $uri -Method $method -Body $body -Session $session -NativeCallback $callback).State
            Start-Sleep -Milliseconds 300
        }
        #endregion

        if ($useKeyVault) { Start-Sleep -Milliseconds 500 }

        if (-not (Get-PurviewBestEstsCookieValue -Session $session)) {
            throw 'Entra login completed without a supported authentication cookie.'
        }
        return Complete-PurviewPortalSignIn -WebSession $session -UserAgent $UserAgent -TenantId $TenantId
    }
}
