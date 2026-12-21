function Complete-PurviewPortalSignIn {
    <#
    .SYNOPSIS
        Completes the purview.microsoft.com landing/bootstrap flow for an authenticated ESTS session.

    .DESCRIPTION
        Finishes the Microsoft Purview portal handoff after an Entra-authenticated session has been
        established. When the caller already has the hidden form fields returned by Entra, those are
        posted directly to the Purview landing endpoint. Otherwise the helper initiates the Purview
        authorize redirect, resolves any ESTS interrupts, and posts the returned form fields to
        purview.microsoft.com to obtain the sccauth portal cookie.
    #>
    [OutputType([Microsoft.PowerShell.Commands.WebRequestSession])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [string]$TenantId,

        [string]$UserAgent = (Get-PurviewDefaultUserAgent),

        [hashtable]$InitialHiddenFields,

        [string]$InitialFormAction
    )

    function Resolve-AuthorizeInterruptResult {
        param(
            [Parameter(Mandatory)]
            $Response
        )

        $currentResponse = $Response
        $lastPageId = $null
        $applicationConfirmed = $false
        $loopCount = 0

        while ($null -ne $currentResponse -and $loopCount -lt 10) {
            $currentAuthState = Get-PurviewAuthStateFromResponse -Response $currentResponse
            Assert-PurviewAuthResponseSuccess -Response $currentResponse -AuthState $currentAuthState
            $currentForm = Get-PurviewPortalCallbackForm -Forms @(Get-PurviewHtmlFormPost -Response $currentResponse -BaseUri $authorizeUrl)
            if ($currentForm) {
                Assert-PurviewAuthenticationComplete -AuthState $currentAuthState
                return $currentForm
            }

            $currentPageId = [string]$currentAuthState.pgid
            if ($currentPageId -notin @('CmsiInterrupt', 'KmsiInterrupt', 'ConvergedSignIn')) {
                Assert-PurviewAuthenticationComplete -AuthState $currentAuthState
                throw 'Failed to exchange the ESTS session into a Purview portal session. The callback form was missing.'
            }

            if ($currentPageId -eq 'CmsiInterrupt' -and $applicationConfirmed) {
                throw 'Entra repeated the application confirmation prompt.'
            }
            if ($currentPageId -eq $lastPageId) {
                Write-Verbose "Stopped the Purview portal authorize handoff after repeating interrupt page '$currentPageId'."
                break
            }

            $lastPageId = $currentPageId
            $loopCount++
            Write-Verbose "Handling Purview portal authorize interrupt '$currentPageId'."

            $interruptMethod = 'GET'
            $interruptUri = $null
            $interruptBody = $null

            switch ($currentPageId) {
                'CmsiInterrupt' {
                    $applicationConfirmed = $true
                    Assert-PurviewPasskeyApplicationClient -Page $currentAuthState -AuthorizationUri $authorizeUrl -ExpectedClientId '80ccca67-54bd-44ab-8625-4b79c4dc7775'
                    $interruptMethod = 'POST'
                    $interruptUri = 'https://login.microsoftonline.com/appverify'
                    $interruptBody = @{
                        ContinueAuth    = 'true'
                        i19             = Get-Random -Minimum 1000 -Maximum 9999
                        canary          = $currentAuthState.canary
                        iscsrfspeedbump = 'false'
                        flowToken       = $currentAuthState.sFT
                        hpgrequestid    = $currentAuthState.correlationId
                        ctx             = $currentAuthState.sCtx
                    }
                }
                'KmsiInterrupt' {
                    $interruptMethod = 'POST'
                    $interruptUri = 'https://login.microsoftonline.com/kmsi'
                    $interruptBody = @{
                        LoginOptions = 1
                        type         = 28
                        ctx          = $currentAuthState.sCtx
                        hpgrequestid = $currentAuthState.correlationId
                        flowToken    = $currentAuthState.sFT
                        canary       = $currentAuthState.canary
                        i19          = 4130
                    }
                }
                'ConvergedSignIn' {
                    $sessionId = if ($null -ne $currentAuthState.arrSessions -and $null -ne $currentAuthState.arrSessions[0].id) {
                        $currentAuthState.arrSessions[0].id
                    }
                    else {
                        $currentAuthState.sessionId
                    }

                    if ([string]::IsNullOrWhiteSpace([string]$sessionId) -or [string]::IsNullOrWhiteSpace([string]$currentAuthState.urlLogin)) {
                        break
                    }

                    $interruptUri = Resolve-PurviewEstsUrl -Url (Add-PurviewUriQueryString -Uri $currentAuthState.urlLogin -Parameters "sessionid=$([uri]::EscapeDataString([string]$sessionId))")
                }
            }

            if ([string]::IsNullOrWhiteSpace([string]$interruptUri)) {
                break
            }

            $currentResponse = Invoke-PurviewEntraPageRequest -Uri $interruptUri -Method $interruptMethod -Body $interruptBody -Session $WebSession -UserAgent $UserAgent
        }

        throw 'Purview portal authorization did not complete within its interrupt limit.'
    }

    if ($UserAgent) {
        $WebSession.UserAgent = $UserAgent
    }

    $landingUri = [uri]'https://purview.microsoft.com/'
    if ($InitialFormAction) {
        $destination = $null
        if (-not [uri]::TryCreate($InitialFormAction, [UriKind]::Absolute, [ref]$destination) -or
            -not (Test-PurviewAuthCallbackUri -Uri $destination) -or $destination.Query) {
            throw 'Entra returned an unexpected Purview callback destination.'
        }
    }

    $hiddenFields = $InitialHiddenFields
    if (-not (Test-PurviewPortalCallbackField -Fields $hiddenFields)) {
        $portalUri = if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
            "https://purview.microsoft.com/?tid=$([uri]::EscapeDataString($TenantId))"
        }
        else {
            $landingUri.AbsoluteUri
        }

        $portalBootstrapResponse = Invoke-PurviewRedirectCapturingWebRequest -Uri $portalUri -Method Get -Session $WebSession -UserAgent $UserAgent
        if ($portalBootstrapResponse.StatusCode -in 200..299) {
            Assert-PurviewAuthenticationComplete -AuthState (Get-PurviewAuthStateFromResponse -Response $portalBootstrapResponse)
            $bootstrapForm = Get-PurviewPortalCallbackForm -Forms @(Get-PurviewHtmlFormPost -Response $portalBootstrapResponse -BaseUri $portalUri)
            if ($bootstrapForm) { $hiddenFields = $bootstrapForm.HiddenFields }
        }
        else {
            $authorizeUrl = Get-PurviewResponseLocation -Response $portalBootstrapResponse
            if ([string]::IsNullOrWhiteSpace($authorizeUrl)) {
                throw 'Failed to determine the Purview portal authorize URL.'
            }

            $authorizeUrl = Resolve-PurviewEstsUrl -Url $authorizeUrl
            $authorizeResponse = Invoke-PurviewEntraPageRequest -Uri $authorizeUrl -Session $WebSession -UserAgent $UserAgent -AllowHttpErrorResponse
            $authorizeForm = Resolve-AuthorizeInterruptResult -Response $authorizeResponse
            $hiddenFields = $authorizeForm.HiddenFields
        }
    }

    if (-not (Test-PurviewPortalCallbackField -Fields $hiddenFields)) {
        throw 'Purview portal sign-in did not return a complete callback form.'
    }

    $landingResponse = Invoke-PurviewRedirectCapturingWebRequest -Session $WebSession -Method Post -Uri $landingUri.AbsoluteUri -Body $hiddenFields -UserAgent $UserAgent
    Assert-PurviewPortalCallbackResponse -Response $landingResponse
    $portalCookie = Find-PurviewSessionCookie -WebSession $WebSession -Name 'sccauth' -EnsurePurviewHost
    if (-not $portalCookie -or [string]::IsNullOrWhiteSpace([string]$portalCookie.Value)) {
        throw 'Purview portal sign-in completed without returning an sccauth cookie.'
    }

    # Return a clean session carrying the authenticated cookie jar and UserAgent
    # without stale Entra Origin/Referer headers mutated by Invoke-WebRequest.
    $cleanSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
    $cleanSession.Cookies = $WebSession.Cookies
    $cleanSession.UserAgent = if (-not [string]::IsNullOrWhiteSpace($UserAgent)) { $UserAgent } else { $WebSession.UserAgent }
    return $cleanSession
}
