function Get-PurviewPortalLoginState {
    <#
    .SYNOPSIS
        Starts the Microsoft Purview portal sign-in bootstrap and returns the Entra login state.
    #>
    [OutputType([pscustomobject])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [string]$Username,

        [string]$TenantId,

        [string]$UserAgent = (Get-PurviewDefaultUserAgent)
    )

    function Get-RedirectLocation {
        param($Response)

        if ($null -eq $Response) {
            return $null
        }

        if ($Response.Headers) {
            if ($Response.Headers.Location) {
                return [string]$Response.Headers.Location
            }
            if ($Response.Headers['Location']) {
                return [string](@($Response.Headers['Location'])[0])
            }
        }

        if ($Response.BaseResponse -and $Response.BaseResponse.Headers -and $Response.BaseResponse.Headers['Location']) {
            return [string]$Response.BaseResponse.Headers['Location']
        }

        return $null
    }

    $portalUri = if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
        "https://purview.microsoft.com/?tid=$([uri]::EscapeDataString($TenantId))"
    }
    else {
        'https://purview.microsoft.com/'
    }

    $bootstrapResponse = $null
    try {
        $bootstrapResponse = Invoke-WebRequest -Debug:$false -Verbose:$false -Uri $portalUri -WebSession $WebSession -MaximumRedirection 0 -UserAgent $UserAgent -ErrorAction Stop
    }
    catch {
        if (-not $_.Exception.Response) {
            throw "The Purview portal sign-in bootstrap failed. $(Get-PurviewSafeFailureDetail -ErrorRecord $_)"
        }

        $bootstrapResponse = $_.Exception.Response
    }

    $loginUrl = Get-RedirectLocation -Response $bootstrapResponse
    if ([string]::IsNullOrWhiteSpace($loginUrl)) {
        throw 'Failed to determine the purview.microsoft.com sign-in URL.'
    }

    $loginUrl = Resolve-PurviewEstsUrl -Url $loginUrl
    if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
        $loginUrl = $loginUrl -replace 'https://login\.microsoftonline\.com/(?:common|organizations)/', "https://login.microsoftonline.com/$TenantId/"
    }

    if (-not [string]::IsNullOrWhiteSpace($Username) -and $loginUrl -notmatch '(?:\?|&)login_hint=') {
        $separator = if ($loginUrl -match '\?') { '&' } else { '?' }
        $loginUrl = $loginUrl + $separator + 'login_hint=' + [uri]::EscapeDataString($Username)
    }

    try {
        $loginResponse = Invoke-WebRequest -Debug:$false -Verbose:$false -Uri $loginUrl -WebSession $WebSession -MaximumRedirection 5 -UserAgent $UserAgent -ErrorAction Stop
    }
    catch {
        throw "The Entra sign-in request failed. $(Get-PurviewSafeFailureDetail -ErrorRecord $_)"
    }

    return [pscustomobject]@{
        LoginUrl = $loginUrl
        Response = $loginResponse
        Config   = Get-PurviewLoginPageConfig -Content $loginResponse.Content
    }
}
