function Invoke-PurviewTemporaryAccessPassAuthentication {
    <#
    .SYNOPSIS
        Performs Temporary Access Pass authentication against Entra ID and returns the
        resulting ESTS authentication artifacts.

    .DESCRIPTION
        Implements the Entra ID TAP web sign-in flow used by the Microsoft 365 admin bootstrap,
        then extracts the resulting ESTS authentication artifacts so they can be passed to Connect-PurviewPortal.

        TAP sign-in is tenant-scoped. The same TenantId is used for the Entra authorize request and is
        typically passed on to Connect-PurviewPortal so the admin portal opens the intended tenant.

        This is an internal function used by Connect-PurviewPortal.

    .PARAMETER Username
        The user principal name (e.g., admin@contoso.com).

    .PARAMETER TemporaryAccessPass
        The Temporary Access Pass as a SecureString.

    .PARAMETER TenantId
        The Entra tenant ID used for the TAP authorize request.

    .PARAMETER UserAgent
        User-Agent string for HTTP requests.

    .OUTPUTS
        PSCustomObject - contains the ESTS authentication cookie value and the authenticated web session.

    .EXAMPLE
        $tap = ConvertTo-SecureString 'ABC12345' -AsPlainText -Force
        Invoke-PurviewTemporaryAccessPassAuthentication -Username 'admin@contoso.com' -TemporaryAccessPass $tap -TenantId '8612f621-73ca-4c12-973c-0da732bc44c2'

        Performs the internal TAP sign-in flow and returns the ESTS authentication artifacts.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Username,

        [Parameter(Mandatory)]
        [SecureString]$TemporaryAccessPass,

        [Parameter(Mandatory)]
        [string]$TenantId,

        [string]$UserAgent = (Get-PurviewDefaultUserAgent)
    )

    $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
    $session.UserAgent = $UserAgent

    Write-Verbose 'Initiating temporary access pass authentication.'
    $loginState = Get-PurviewPortalLoginState -WebSession $session -Username $Username -TenantId $TenantId -UserAgent $UserAgent
    $config = $loginState.Config

    if (-not $config) {
        throw 'Unexpected response from the Purview portal TAP authentication bootstrap.'
    }

    $tapHandle = [IntPtr]::Zero
    $plainTap = $null

    try {
        $tapHandle = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($TemporaryAccessPass)
        $plainTap = [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($tapHandle)

        $loginBody = [ordered]@{
            login             = $Username
            loginfmt          = $Username
            accesspass        = $plainTap
            ps                = '56'
            psRNGCDefaultType = '1'
            psRNGCEntropy     = ''
            psRNGCSLK         = [string]$config.sFT
            canary            = [string]$config.canary
            ctx               = [string]$config.sCtx
            hpgrequestid      = [string]$(if ($config.sessionId) { $config.sessionId } else { $config.correlationId })
            flowToken         = [string]$config.sFT
            PPSX              = ''
            NewUser           = '1'
            FoundMSAs         = ''
            fspost            = '0'
            i21               = '0'
            CookieDisclosure  = '0'
            IsFidoSupported   = '1'
            isSignupPost      = '0'
            DfpArtifact       = ''
            i19               = '10000'
        }
        $encodedLoginBody = ConvertTo-PurviewFormUrlEncodedBody -Data $loginBody
    } finally {
        $plainTap = $null
        if ($tapHandle -ne [IntPtr]::Zero) {
            [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($tapHandle)
        }
    }

    $currentUrl = Resolve-PurviewAuthAbsoluteUri -Uri $(if ($config.urlPost) { $config.urlPost } else { 'https://login.microsoftonline.com/common/login' }) -BaseUri 'https://login.microsoftonline.com/'
    $currentMethod = 'POST'
    $currentBody = $encodedLoginBody

    $completed = $false
    for ($step = 0; $step -lt 15; $step++) {
        $currentUrl = Assert-PurviewPasskeyEntraUri $currentUrl
        $response = Invoke-PurviewRedirectCapturingWebRequest -Uri $currentUrl -Method $currentMethod -Session $session -Body $currentBody -AllowHttpErrorResponse
        $location = Get-PurviewResponseLocation -Response $response
        if ($location) {
            if ($currentMethod -eq 'POST' -and $response.StatusCode -in 307, 308) {
                throw 'TAP authentication refused a POST-preserving redirect.'
            }
            $nextUri = [uri](Resolve-PurviewAuthAbsoluteUri -Uri $location -BaseUri $currentUrl)
            $query = ConvertFrom-PurviewAuthQueryString -Query $nextUri.Query
            if ($query['error']) { throw 'TAP authentication redirected to an error page.' }
            if ($query.GetValues('code')) {
                if (-not (Test-PurviewAuthCallbackUri -Uri $nextUri) -or
                    $query.GetValues('code').Count -ne 1 -or [string]::IsNullOrWhiteSpace($query['code'])) {
                    throw 'TAP authentication redirected to an unexpected callback destination.'
                }
                $completed = $true
                break
            }
            $currentUrl = $nextUri.AbsoluteUri
            $currentMethod = 'GET'
            $currentBody = $null
            continue
        }

        $parsedState = Get-PurviewAuthStateFromResponse -Response $response
        Assert-PurviewAuthenticationComplete -AuthState $parsedState
        if ($response.StatusCode -notin 200..299) { throw 'TAP authentication returned an unsuccessful response.' }
        $formPost = Get-PurviewHtmlFormPost -Response $response
        if ($formPost) {
            $formUri = [uri](Resolve-PurviewAuthAbsoluteUri -Uri $formPost.Action -BaseUri $currentUrl)
            if ((Test-PurviewAuthCallbackUri -Uri $formUri) -and -not $formUri.Query) {
                foreach ($field in 'code', 'id_token', 'state', 'session_state') {
                    if ([string]::IsNullOrWhiteSpace([string]$formPost.Fields[$field])) {
                        throw 'TAP authentication returned an incomplete Purview callback form.'
                    }
                }
                $callbackResponse = Invoke-PurviewRedirectCapturingWebRequest -Uri 'https://purview.microsoft.com/' -Method Post -Session $session -Body $formPost.Body -ContentType 'application/x-www-form-urlencoded'
                if (-not (Get-PurviewResponseLocation -Response $callbackResponse)) {
                    Assert-PurviewAuthResponseSuccess -Response $callbackResponse
                }
                $completed = $true
                break
            }
            $currentUrl = $formUri.AbsoluteUri
            $currentMethod = 'POST'
            $currentBody = $formPost.Body
            continue
        }
        $completed = $true
        break
    }
    if (-not $completed) { throw 'TAP authentication exceeded the continuation limit.' }

    $bestCookie = Get-PurviewBestEstsCookieValue -Session $session
    if (-not $bestCookie) {
        throw 'No ESTS authentication cookie was found after TAP authentication.'
    }

    Write-Verbose 'Obtained an ESTS authentication cookie.'
    return New-PurviewEstsAuthenticationResult -WebSession $session -EstsAuthCookieValue $bestCookie
}


function Test-PurviewAuthCallbackUri {
    param([uri]$Uri)

    return $Uri.IsAbsoluteUri -and $Uri.Scheme -eq 'https' -and $Uri.Host -eq 'purview.microsoft.com' -and
        $Uri.Port -eq 443 -and -not $Uri.UserInfo -and $Uri.AbsolutePath -ceq '/' -and -not $Uri.Fragment
}
