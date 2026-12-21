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

    function Get-HiddenFormFieldMap {
        param(
            [Parameter(Mandatory)]
            [string]$Html
        )

        $fields = @{}
        $inputMatches = [System.Text.RegularExpressions.Regex]::Matches($Html, '<input\b[^>]*>', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
        foreach ($inputMatch in $inputMatches) {
            $tag = $inputMatch.Value
            if ($tag -notmatch 'type=["'']hidden["'']') {
                continue
            }

            $nameMatch = [System.Text.RegularExpressions.Regex]::Match($tag, 'name=["''](?<name>[^"'']+)["'']', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
            if (-not $nameMatch.Success) {
                continue
            }

            $valueMatch = [System.Text.RegularExpressions.Regex]::Match($tag, 'value=["''](?<value>[^"'']*)["'']', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
            $fieldValue = if ($valueMatch.Success) {
                [System.Net.WebUtility]::HtmlDecode($valueMatch.Groups['value'].Value)
            }
            else {
                ''
            }

            $fields[$nameMatch.Groups['name'].Value] = $fieldValue
        }

        return $fields
    }

    function Get-FormAction {
        param(
            [Parameter(Mandatory)]
            [string]$Html
        )

        $formMatch = [regex]::Match($Html, '<form\b[^>]*action=["''](?<value>[^"'']+)["'']', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
        if (-not $formMatch.Success) {
            return $null
        }

        return [System.Net.WebUtility]::HtmlDecode($formMatch.Groups['value'].Value)
    }

    function Get-MissingRequiredFieldName {
        param(
            [Parameter(Mandatory)]
            [hashtable]$Fields
        )

        return @(
            $requiredFields | Where-Object {
                -not $Fields.ContainsKey($_) -or [string]::IsNullOrWhiteSpace([string]$Fields[$_])
            }
        )
    }

    function Get-AuthorizeInterruptState {
        param(
            $Response
        )

        if ($null -eq $Response -or -not $Response.PSObject.Properties['Content']) {
            return $null
        }

        $responseContent = [string]$Response.Content
        if ([string]::IsNullOrWhiteSpace($responseContent) -or $responseContent -notmatch '\$Config\s*=\s*\{') {
            return $null
        }

        try {
            return Get-PurviewLoginPageConfig -Content $responseContent
        }
        catch {
            Write-Verbose 'Could not parse the ESTS page config while resolving the Purview portal authorize handoff.'
            return $null
        }
    }

    function Resolve-AuthorizeInterruptResult {
        param(
            [Parameter(Mandatory)]
            $Response
        )

        $currentResponse = $Response
        $lastPageId = $null
        $loopCount = 0

        while ($null -ne $currentResponse -and $loopCount -lt 10) {
            $currentContent = if ($currentResponse.PSObject.Properties['Content']) {
                [string]$currentResponse.Content
            }
            else {
                $null
            }

            $currentHiddenFields = if ([string]::IsNullOrWhiteSpace($currentContent)) {
                @{}
            }
            else {
                Get-HiddenFormFieldMap -Html $currentContent
            }

            $currentMissingFields = @(Get-MissingRequiredFieldName -Fields $currentHiddenFields)
            $currentFormAction = if ([string]::IsNullOrWhiteSpace($currentContent)) {
                $null
            }
            else {
                Get-FormAction -Html $currentContent
            }

            $currentAuthState = Get-AuthorizeInterruptState -Response $currentResponse
            if ($currentMissingFields.Count -eq 0) {
                Assert-PurviewAuthenticationComplete -AuthState $currentAuthState
            }
            if ($currentMissingFields.Count -eq 0 -or -not $currentAuthState -or [string]::IsNullOrWhiteSpace([string]$currentAuthState.pgid)) {
                return [pscustomobject]@{
                    Response      = $currentResponse
                    HiddenFields  = $currentHiddenFields
                    MissingFields = $currentMissingFields
                    FormAction    = $currentFormAction
                    AuthState     = $currentAuthState
                }
            }

            $currentPageId = [string]$currentAuthState.pgid
            if ($currentPageId -notin @('CmsiInterrupt', 'KmsiInterrupt', 'ConvergedSignIn')) {
                return [pscustomobject]@{
                    Response      = $currentResponse
                    HiddenFields  = $currentHiddenFields
                    MissingFields = $currentMissingFields
                    FormAction    = $currentFormAction
                    AuthState     = $currentAuthState
                }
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

        $finalContent = if ($currentResponse -and $currentResponse.PSObject.Properties['Content']) {
            [string]$currentResponse.Content
        }
        else {
            $null
        }

        $finalHiddenFields = if ([string]::IsNullOrWhiteSpace($finalContent)) {
            @{}
        }
        else {
            Get-HiddenFormFieldMap -Html $finalContent
        }

        return [pscustomobject]@{
            Response      = $currentResponse
            HiddenFields  = $finalHiddenFields
            MissingFields = @(Get-MissingRequiredFieldName -Fields $finalHiddenFields)
            FormAction    = if ([string]::IsNullOrWhiteSpace($finalContent)) { $null } else { Get-FormAction -Html $finalContent }
            AuthState     = Get-AuthorizeInterruptState -Response $currentResponse
        }
    }

    if ($UserAgent) {
        $WebSession.UserAgent = $UserAgent
    }

    $requiredFields = 'code', 'id_token', 'state', 'session_state'
    $hiddenFields = if ($InitialHiddenFields) { $InitialHiddenFields } else { @{} }
    $missingFields = @(Get-MissingRequiredFieldName -Fields $hiddenFields)

    if ($missingFields.Count -gt 0) {
        $portalUri = if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
            "https://purview.microsoft.com/?tid=$([uri]::EscapeDataString($TenantId))"
        }
        else {
            'https://purview.microsoft.com/'
        }

        $portalBootstrapResponse = Invoke-PurviewRedirectCapturingWebRequest -Uri $portalUri -Method Get -Session $WebSession -UserAgent $UserAgent

        $portalBootstrapContent = if ($portalBootstrapResponse.PSObject.Properties['Content']) {
            [string]$portalBootstrapResponse.Content
        }
        else {
            $null
        }

        $hiddenFields = @{}
        if ($portalBootstrapContent) {
            $hiddenFields = Get-HiddenFormFieldMap -Html $portalBootstrapContent
        }

        $missingFields = @(Get-MissingRequiredFieldName -Fields $hiddenFields)
        if ($missingFields.Count -gt 0) {
            $authorizeUrl = Get-PurviewResponseLocation -Response $portalBootstrapResponse
            if (-not [string]::IsNullOrWhiteSpace($authorizeUrl)) {
                $authorizeUrl = Resolve-PurviewEstsUrl -Url $authorizeUrl
            }

            if ([string]::IsNullOrWhiteSpace($authorizeUrl)) {
                throw 'Failed to determine the Purview portal authorize URL.'
            }

            $authorizeResponse = Invoke-PurviewEntraPageRequest -Uri $authorizeUrl -Session $WebSession -UserAgent $UserAgent -AllowHttpErrorResponse

            $authorizeResult = Resolve-AuthorizeInterruptResult -Response $authorizeResponse
            $hiddenFields = $authorizeResult.HiddenFields
            $missingFields = $authorizeResult.MissingFields
            if ($missingFields.Count -gt 0) {
                $authorizeConfig = $authorizeResult.AuthState

                $diagnosticParts = @(
                    "Missing response fields: $($missingFields -join ', ')"
                )
                if ($authorizeConfig -and $authorizeConfig.PSObject.Properties['sErrorCode'] -and $authorizeConfig.sErrorCode) {
                    $diagnosticParts += Get-PurviewSafeFailureDetail -ServiceCode $authorizeConfig.sErrorCode
                }
                if ($authorizeConfig -and $authorizeConfig.PSObject.Properties['arrSessions'] -and $authorizeConfig.arrSessions) {
                    $diagnosticParts += "arrSessions: $(@($authorizeConfig.arrSessions).Count)"
                }

                throw "Failed to exchange the ESTS session into a Purview portal session. $($diagnosticParts -join '; ')."
            }

            $InitialFormAction = if ($InitialFormAction) { $InitialFormAction } else { $authorizeResult.FormAction }
        }
    }

    $landingUri = 'https://purview.microsoft.com/'
    if (-not [string]::IsNullOrWhiteSpace($InitialFormAction) -and $InitialFormAction -ne $landingUri) {
        throw 'Entra returned an unexpected Purview callback destination.'
    }

    # The callback can set sccauth on a redirect response. Keep the form body
    # on the fixed callback endpoint and let subsequent portal requests use the cookie.
    $null = Invoke-PurviewRedirectCapturingWebRequest -Session $WebSession -Method Post -Uri $landingUri -Body $hiddenFields -UserAgent $UserAgent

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
