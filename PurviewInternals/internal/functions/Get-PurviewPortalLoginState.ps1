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

    $portalUri = if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
        "https://purview.microsoft.com/?tid=$([uri]::EscapeDataString($TenantId))"
    }
    else {
        'https://purview.microsoft.com/'
    }

    $bootstrapResponse = Invoke-PurviewRedirectCapturingWebRequest -Method Get -Uri $portalUri -Session $WebSession -UserAgent $UserAgent
    $loginUrl = Get-PurviewResponseLocation -Response $bootstrapResponse
    if ([string]::IsNullOrWhiteSpace($loginUrl)) {
        throw 'Failed to determine the purview.microsoft.com sign-in URL.'
    }

    $loginUrl = (Assert-PurviewPasskeyEntraUri (Resolve-PurviewEstsUrl -Url $loginUrl)).AbsoluteUri
    if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
        $loginUrl = $loginUrl -replace 'https://login\.microsoftonline\.com/(?:common|organizations)/', "https://login.microsoftonline.com/$TenantId/"
    }

    if (-not [string]::IsNullOrWhiteSpace($Username) -and $loginUrl -notmatch '(?:\?|&)login_hint=') {
        $separator = if ($loginUrl -match '\?') { '&' } else { '?' }
        $loginUrl = $loginUrl + $separator + 'login_hint=' + [uri]::EscapeDataString($Username)
    }

    $loginResponse = Invoke-PurviewEntraPageRequest -Uri $loginUrl -Session $WebSession -UserAgent $UserAgent

    return [pscustomobject]@{
        LoginUrl = $loginUrl
        Response = $loginResponse
        Config   = Get-PurviewLoginPageConfig -Content $loginResponse.Content
    }
}
