function Set-PurviewConnectionSettings {
    <#
    .SYNOPSIS
    Initializes the current PowerShell session with an existing portal connection.

    .EXAMPLE
    Set-PurviewConnectionSettings -WebSession $webSession | Out-Null

    Validates an existing WebRequestSession supplied by the caller. Use Connect-PurviewPortal for interactive sign-in.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'ConnectionSettings is singular by design')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates only the in-memory session state for the current PowerShell session')]
    [CmdletBinding(DefaultParameterSetName = 'Manual')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Manual')]
        $SccAuth,

        [Parameter(ParameterSetName = 'Manual')]
        $Xsrf,

        [Parameter(Mandatory, ParameterSetName = 'WebSession')]
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [string]$TenantId,

        [string]$ClientVersion,

        [string]$UserAgent,

        [string]$AuthSource = 'PortalCookies',

        [string]$AuthFlow,

        [string]$BrowserPath,

        [string]$BrowserProfilePath,

        [switch]$SkipValidation
    )

    $settings = @{
        TenantId           = $TenantId
        ClientVersion      = $ClientVersion
        UserAgent          = $UserAgent
        AuthSource         = $AuthSource
        AuthFlow           = $AuthFlow
        BrowserPath        = $BrowserPath
        BrowserProfilePath = $BrowserProfilePath
        SkipValidation     = $SkipValidation
    }
    if ($PSCmdlet.ParameterSetName -eq 'WebSession') {
        $settings.WebSession = $WebSession
    }
    else {
        $settings.SccAuth = $SccAuth
        if ($PSBoundParameters.ContainsKey('Xsrf')) {
            $settings.Xsrf = $Xsrf
        }
    }

    $connection = Set-PurviewConnectionSettingsCore @settings
    return Copy-PurviewJsonValue -Value $connection
}
