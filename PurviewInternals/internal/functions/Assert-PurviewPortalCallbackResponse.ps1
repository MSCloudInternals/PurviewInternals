function Test-PurviewAuthCallbackUri {
    param([uri]$Uri)

    return (Test-PurviewAuthPortalOrigin -Uri $Uri) -and $Uri.AbsolutePath -ceq '/' -and -not $Uri.Fragment
}

function Test-PurviewAuthPortalOrigin {
    param([uri]$Uri)

    return $Uri.IsAbsoluteUri -and $Uri.Scheme -eq 'https' -and $Uri.Host -eq 'purview.microsoft.com' -and
        $Uri.Port -eq 443 -and -not $Uri.UserInfo
}

function Assert-PurviewPortalCallbackResponse {
    param($Response)

    $authState = Get-PurviewAuthStateFromResponse -Response $Response
    Assert-PurviewAuthenticationComplete -AuthState $authState
    if ($Response.StatusCode -in 200..299) { return }
    if ($Response.StatusCode -in 307, 308) { throw 'The Purview callback refused a POST-preserving redirect.' }
    if ($Response.StatusCode -notin 301, 302, 303) {
        Assert-PurviewAuthResponseSuccess -Response $Response -AuthState $authState
    }

    $location = Get-PurviewResponseLocation -Response $Response
    $destination = $null
    if (-not $location -or -not [uri]::TryCreate([uri]'https://purview.microsoft.com/', $location, [ref]$destination) -or
        -not (Test-PurviewAuthPortalOrigin -Uri $destination)) {
        throw 'The Purview callback redirected to an unexpected destination.'
    }
    $query = ConvertFrom-PurviewAuthQueryString -Query $destination.Query
    if ('error' -in $query.AllKeys -or 'error_description' -in $query.AllKeys) {
        throw 'The Purview callback reported an authentication error.'
    }
}
