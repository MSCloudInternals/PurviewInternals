function Assert-PurviewAuthenticationComplete {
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

    if ($AuthState.pgid -or $AuthState.arrUserProofs -or $AuthState.urlBeginAuth -or
        $AuthState.bMfaRequired -or $AuthState.MfaRequired -or $AuthState.Success -eq $false) {
        throw 'Entra sign-in still requires an interaction. Complete the MFA or sign-in prompt in the browser.'
    }
}
