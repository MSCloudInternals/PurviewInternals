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
    $portalCallbackCompleted = $false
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
            if ('error' -in $query.AllKeys -or 'error_description' -in $query.AllKeys) { throw 'TAP authentication redirected to an error page.' }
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
        $forms = @(Get-PurviewHtmlFormPost -Response $response -BaseUri $currentUrl)
        $callbackForm = Get-PurviewPortalCallbackForm -Forms $forms
        if ($callbackForm) {
            $body = ConvertTo-PurviewFormUrlEncodedBody -Data $callbackForm.HiddenFields
            $callbackResponse = Invoke-PurviewRedirectCapturingWebRequest -Uri $callbackForm.Action.AbsoluteUri -Method Post -Session $session -Body $body -ContentType 'application/x-www-form-urlencoded'
            Assert-PurviewPortalCallbackResponse -Response $callbackResponse
            $portalCallbackCompleted = $true
            $completed = $true
            break
        }

        $continuationForms = @($forms | Where-Object { $_.Action -and $_.Fields.psbase.Count })
        if ($continuationForms.Count -gt 1) { throw 'TAP authentication returned ambiguous continuation forms.' }
        if ($continuationForms.Count -eq 1) {
            $form = $continuationForms[0]
            $currentUrl = $form.Action.AbsoluteUri
            $currentMethod = 'POST'
            $currentBody = ConvertTo-PurviewFormUrlEncodedBody -Data $form.Fields
            continue
        }
        $completed = $true
        break
    }
    if (-not $completed) { throw 'TAP authentication exceeded the continuation limit.' }

    $bestCookie = Get-PurviewBestEstsCookieValue -Session $session
    $portalCookie = if ($portalCallbackCompleted) {
        Find-PurviewSessionCookie -WebSession $session -Name 'sccauth' -EnsurePurviewHost
    }
    if (-not $bestCookie -and [string]::IsNullOrWhiteSpace($portalCookie.Value)) {
        throw 'No supported authentication cookie was found after TAP authentication.'
    }

    return New-PurviewEstsAuthenticationResult -WebSession $session -EstsAuthCookieValue ([string]$bestCookie)
}
