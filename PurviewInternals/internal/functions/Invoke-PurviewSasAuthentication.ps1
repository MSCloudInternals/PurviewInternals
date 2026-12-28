function Get-PurviewSasProcessRequestState {
    [OutputType([string])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$SelectedMethod,

        [Parameter(Mandatory)]
        $BeginAuth,

        [Parameter(Mandatory)]
        $AuthState
    )

    if ($SelectedMethod -eq 'PhoneAppNotification' -and $BeginAuth.Ctx) {
        return [string]$BeginAuth.Ctx
    }

    if ($BeginAuth.MobileAppAuthDetails -and $BeginAuth.MobileAppAuthDetails.AuthAppState) {
        return [string]$BeginAuth.MobileAppAuthDetails.AuthAppState
    }

    if ($BeginAuth.Ctx) {
        return [string]$BeginAuth.Ctx
    }

    if ($AuthState.sCtx) {
        return [string]$AuthState.sCtx
    }

    return $null
}

function Add-PurviewUriQueryString {
    [OutputType([string])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Uri,

        [Parameter(Mandatory)]
        [string[]]$Parameters
    )

    $separator = if ($Uri -match '\?') { '&' } else { '?' }
    return ($Uri + $separator + ($Parameters -join '&'))
}

function Invoke-PurviewSasBeginAuth {
    [OutputType([object])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$SelectedMethod,

        [Parameter(Mandatory)]
        $AuthState,

        [Parameter(Mandatory)]
        [Microsoft.PowerShell.Commands.WebRequestSession]$Session,

        [Parameter(Mandatory)]
        [hashtable]$Headers,

        [Parameter(Mandatory)]
        [string]$BeginAuthUri,

        [string]$FailureLabel = 'MFA'
    )

    $beginBody = @{
        AuthMethodId = $SelectedMethod
        Method       = 'BeginAuth'
        ctx          = $AuthState.sCtx
        flowToken    = $AuthState.sFT
    } | ConvertTo-Json

    Write-Verbose 'Calling SAS/BeginAuth...'
    $beginAuth = Invoke-PurviewAuthRestMethod -Method Post `
        -Uri (Assert-PurviewPasskeyEntraUri $BeginAuthUri) `
        -Body $beginBody -ContentType 'application/json' `
        -Headers $Headers `
        -WebSession $Session

    $isPushDuplicateBeginAuth = (
        $SelectedMethod -eq 'PhoneAppNotification' -and
        $beginAuth -and
        $beginAuth.ErrCode -eq 500121 -and
        $beginAuth.ResultValue -eq 'UserAuthFailedDuplicateRequest' -and
        $beginAuth.FlowToken -and
        $beginAuth.Ctx
    )

    $success = ConvertFrom-PurviewBooleanValue $beginAuth.Success
    if ($isPushDuplicateBeginAuth) {
        Write-Verbose "BeginAuth returned UserAuthFailedDuplicateRequest for $FailureLabel. Continuing with polling using the returned continuation state."
        if (-not $beginAuth.SessionId -or $beginAuth.SessionId -eq '00000000-0000-0000-0000-000000000000') {
            $beginAuth.SessionId = $AuthState.sessionId
        }
    } elseif (-not $success -and $beginAuth.ErrCode -ne 0) {
        throw "$FailureLabel BeginAuth failed. $(Get-PurviewSafeFailureDetail -ServiceCode $beginAuth.ErrCode)"
    }

    Write-Verbose "BeginAuth completed. Success=$success."
    return $beginAuth
}

function Invoke-PurviewSasPushNotificationPolling {
    [OutputType([object])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$SelectedMethod,

        [Parameter(Mandatory)]
        $BeginAuth,

        [Parameter(Mandatory)]
        $AuthState,

        [Parameter(Mandatory)]
        [Microsoft.PowerShell.Commands.WebRequestSession]$Session,

        [Parameter(Mandatory)]
        [hashtable]$Headers,

        [Parameter(Mandatory)]
        [string]$EndAuthUri,

        [Parameter(Mandatory)]
        [datetime]$Deadline,

        [ValidateRange(1, 30)]
        [int]$PollingIntervalSeconds = 3,

        [string]$FailureLabel = 'Push notification',

        [string]$TimeoutMessage
    )

    $pollCount = 0
    $useGetForPushPolling = ConvertFrom-PurviewBooleanValue $AuthState.fSasEndAuthPostToGetSwitch
    $lastPollStart = $null
    $lastPollEnd = $null
    $processAuthPollStart = $null
    $processAuthPollEnd = $null

    while ((Get-Date) -lt $Deadline) {
        Start-Sleep -Seconds $PollingIntervalSeconds
        if ((Get-Date) -ge $Deadline) { break }
        $pollCount++

        $pollStarted = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()

        if ($useGetForPushPolling) {
            $pollParams = @(
                "authMethodId=$([uri]::EscapeDataString($SelectedMethod))",
                "pollCount=$pollCount"
            )
            if ($lastPollStart) {
                $pollParams += "lastPollStart=$lastPollStart"
            }
            if ($lastPollEnd) {
                $pollParams += "lastPollEnd=$lastPollEnd"
            }

            $pollUri = Add-PurviewUriQueryString -Uri (Assert-PurviewPasskeyEntraUri $EndAuthUri) -Parameters $pollParams
            $pollBody = $null
            $pollResult = Invoke-PurviewAuthRestMethod -Method Get `
                -Uri (Assert-PurviewPasskeyEntraUri $pollUri) `
                -WebSession $Session

            $shouldFallbackToPostPolling = (
                $pollResult -and
                $pollResult.ErrCode -eq 500121 -and
                -not $pollResult.FlowToken -and
                -not $pollResult.SessionId -and
                -not $pollResult.Ctx
            )

            if ($shouldFallbackToPostPolling) {
                if ((Get-Date) -ge $Deadline) { break }
                Write-Verbose 'Initial GET-based push polling failed without continuation state. Falling back to POST-based polling.'
                $useGetForPushPolling = $false
                $pollBody = @{
                    AuthMethodId = $SelectedMethod
                    Method       = 'EndAuth'
                    SessionId    = $BeginAuth.SessionId
                    FlowToken    = $BeginAuth.FlowToken
                    Ctx          = $BeginAuth.Ctx
                    PollCount    = $pollCount
                } | ConvertTo-Json

                $pollUri = $EndAuthUri
                $pollResult = Invoke-PurviewAuthRestMethod -Method Post `
                    -Uri (Assert-PurviewPasskeyEntraUri $pollUri) `
                    -Body $pollBody -ContentType 'application/json' `
                    -Headers $Headers `
                    -WebSession $Session
            }
        } else {
            $pollBody = @{
                AuthMethodId = $SelectedMethod
                Method       = 'EndAuth'
                SessionId    = $BeginAuth.SessionId
                FlowToken    = $BeginAuth.FlowToken
                Ctx          = $BeginAuth.Ctx
                PollCount    = $pollCount
            } | ConvertTo-Json

            $pollUri = $EndAuthUri
            $pollResult = Invoke-PurviewAuthRestMethod -Method Post `
                -Uri (Assert-PurviewPasskeyEntraUri $pollUri) `
                -Body $pollBody -ContentType 'application/json' `
                -Headers $Headers `
                -WebSession $Session
        }

        $pollEnded = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
        if ($null -eq $processAuthPollStart) {
            $processAuthPollStart = $pollStarted
            $processAuthPollEnd = $pollEnded
        }
        $lastPollStart = $pollStarted
        $lastPollEnd = $pollEnded

        Write-Verbose "Poll ${pollCount}: Success=$(ConvertFrom-PurviewBooleanValue $pollResult.Success)."

        if (Test-PurviewMfaAuthSucceeded -Response $pollResult) {
            return [pscustomobject]@{
                BeginAuth            = $pollResult
                PollCount            = $pollCount
                ProcessAuthPollStart = $processAuthPollStart
                ProcessAuthPollEnd   = $processAuthPollEnd
            }
        }

        if ($pollResult.ResultValue -ne 'AuthenticationPending') {
            throw "$FailureLabel was denied or failed."
        }

        if (-not (ConvertFrom-PurviewBooleanValue $pollResult.Retry)) {
            throw "$FailureLabel timed out. Retry is false."
        }
    }

    if ($TimeoutMessage) {
        throw ($TimeoutMessage -f ($pollCount * $PollingIntervalSeconds))
    }

    throw "$FailureLabel did not complete before the timeout expired."
}

function Invoke-PurviewSasProcessAuth {
    [OutputType([object])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$SelectedMethod,

        [Parameter(Mandatory)]
        [string]$Username,

        [Parameter(Mandatory)]
        $BeginAuth,

        [Parameter(Mandatory)]
        $AuthState,

        [Parameter(Mandatory)]
        [Microsoft.PowerShell.Commands.WebRequestSession]$Session,

        [Parameter(Mandatory)]
        [hashtable]$Headers,

        [Parameter(Mandatory)]
        [string]$ProcessAuthUri,

        [Nullable[long]]$MfaLastPollStart,

        [Nullable[long]]$MfaLastPollEnd,

        [string]$MissingProcessRequestMessage = 'Authentication completed, but no ProcessAuth request state was returned.'
    )

    $processRequest = Get-PurviewSasProcessRequestState -SelectedMethod $SelectedMethod -BeginAuth $BeginAuth -AuthState $AuthState
    if (-not $processRequest) {
        throw $MissingProcessRequestMessage
    }

    $processBody = Get-PurviewProcessAuthRequestBody `
        -SelectedMethod $SelectedMethod `
        -Username $Username `
        -ProcessRequest $processRequest `
        -BeginAuth $BeginAuth `
        -AuthState $AuthState `
        -MfaLastPollStart $MfaLastPollStart `
        -MfaLastPollEnd $MfaLastPollEnd

    $processContentType = if ($processBody -is [string]) {
        'application/json'
    } else {
        'application/x-www-form-urlencoded'
    }

    Write-Verbose 'Calling SAS/ProcessAuth...'
    $processResponse = Invoke-PurviewRedirectCapturingWebRequest `
        -Method Post `
        -Uri (Assert-PurviewPasskeyEntraUri $ProcessAuthUri) `
        -Body $processBody `
        -ContentType $processContentType `
        -Headers $Headers `
        -Session $Session -AllowHttpErrorResponse

    $processResponseState = Get-PurviewAuthStateFromResponse -Response $processResponse

    if (Test-PurviewProcessAuthRetryableError -ParsedState $processResponseState) {
        $formProcessBody = [ordered]@{
            type         = 22
            request      = $processRequest
            flowToken    = $BeginAuth.FlowToken
            canary       = $AuthState.canary
            hpgrequestid = $AuthState.correlationId
        }

        if ($SelectedMethod -eq 'PhoneAppNotification') {
            $formProcessBody['mfaAuthMethod'] = $SelectedMethod
            $formProcessBody['login'] = $Username
            $formProcessBody['sacxt'] = ''
            $formProcessBody['hideSmsInMfaProofs'] = 'false'
            if ($null -ne $MfaLastPollStart) {
                $formProcessBody['mfaLastPollStart'] = [string]$MfaLastPollStart
            }
            if ($null -ne $MfaLastPollEnd) {
                $formProcessBody['mfaLastPollEnd'] = [string]$MfaLastPollEnd
            }
            if ($null -ne $AuthState.i19) {
                $formProcessBody['i19'] = [string]$AuthState.i19
            }
        } else {
            $formProcessBody['ctx'] = $BeginAuth.Ctx
        }

        Write-Verbose 'ProcessAuth returned a retryable request parsing error. Retrying with login-form style field names.'
        $processResponse = Invoke-PurviewRedirectCapturingWebRequest `
            -Method Post `
            -Uri (Assert-PurviewPasskeyEntraUri $ProcessAuthUri) `
            -Body $formProcessBody `
            -ContentType 'application/x-www-form-urlencoded' `
            -Headers $Headers `
            -Session $Session -AllowHttpErrorResponse

        $processResponseState = Get-PurviewAuthStateFromResponse -Response $processResponse
    }

    # Retryable service errors are handled above. The final failure response is never an auth artifact.
    if ($processResponse.StatusCode -notin 200..299 -and -not (Get-PurviewResponseLocation -Response $processResponse)) {
        Assert-PurviewAuthResponseSuccess -Response $processResponse -AuthState $processResponseState
    }

    return [pscustomobject]@{
        Outcome              = Resolve-PurviewAuthenticationResponse -Response $processResponse -Session $Session
        ProcessResponse      = $processResponse
        ProcessResponseState = $processResponseState
    }
}
