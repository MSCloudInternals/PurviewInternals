function Assert-PurviewAuthenticationHasNoError {
    param($AuthState)

    foreach ($name in 'sErrorCode', 'iErrorCode', 'errorCode', 'error', 'sErrTxt', 'strServiceExceptionMessage') {
        $value = $AuthState.$name
        if ($null -eq $value -or ($value -is [string] -and $value -in '', '0') -or
            (($value -is [int] -or $value -is [long]) -and $value -eq 0)) { continue }
        if ($name -in 'sErrorCode', 'iErrorCode', 'errorCode', 'error') {
            throw "Entra authentication failed. $(Get-PurviewSafeFailureDetail -ServiceCode $value)"
        }
        throw 'Entra authentication failed. Details suppressed.'
    }
}

function Assert-PurviewAuthenticationComplete {
    param($AuthState, [switch]$AllowPendingPage)

    Assert-PurviewAuthenticationHasNoError -AuthState $AuthState
    if ((-not $AllowPendingPage -and $AuthState.pgid) -or $AuthState.arrUserProofs -or $AuthState.urlBeginAuth -or
        $AuthState.bMfaRequired -or $AuthState.MfaRequired -or $AuthState.Success -eq $false) {
        throw 'Entra sign-in still requires an interaction. Complete the MFA or sign-in prompt in the browser.'
    }
}

function Assert-PurviewAuthResponseSuccess {
    param($Response, $AuthState)

    if ($Response.StatusCode -in 200..299) { return }
    Assert-PurviewAuthenticationHasNoError -AuthState $AuthState
    $status = $Response.StatusCode
    if ($status -is [int] -or $status -is [Net.HttpStatusCode]) {
        throw "Entra returned an unsuccessful authentication response (HTTP $([int]$status))."
    }
    throw 'Entra returned an authentication response without a valid HTTP status.'
}
