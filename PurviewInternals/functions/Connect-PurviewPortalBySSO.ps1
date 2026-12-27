function Connect-PurviewPortalBySSO {
    <#
    .SYNOPSIS
    Connects to the Microsoft Purview portal through browser-managed single sign-on.

    .DESCRIPTION
    Calls Connect-PurviewPortal -SSO. The dedicated SSO profile can reuse browser
    sign-in state or supported Windows browser SSO. Use -Visible when sign-in
    requires interaction. Microsoft Graph verifies the tenant before the module
    makes the connection active.

    .PARAMETER TenantId
    Specifies an optional nonempty tenant GUID. The organization returned by
    Microsoft Graph must match it. When omitted, Graph supplies the tenant ID.

    .PARAMETER Visible
    Opens the SSO browser window to complete sign-in prompts.

    .PARAMETER TimeoutSeconds
    Sets the timeout for browser startup and sign-in, from 30 to 1800 seconds.
    Defaults to 30 seconds headless or 180 seconds visible.

    .PARAMETER BrowserPath
    Selects a trusted Chromium browser executable or launcher. Windows and Linux
    have automatic discovery. On macOS, supply an explicit executable path and
    ProfilePath.

    .PARAMETER ProfilePath
    Selects a dedicated persistent SSO profile directory. Reuse the same browser
    and profile to reuse sign-in state.

    .PARAMETER UserAgent
    Overrides the user agent for the SSO browser and portal requests.

    .EXAMPLE
    Connect-PurviewPortalBySSO

    Attempts headless SSO using the default dedicated profile.

    .EXAMPLE
    Connect-PurviewPortalBySSO -Visible

    Opens a browser to complete sign-in and prepare the profile for later use.

    .LINK
    Connect-PurviewPortal

    .LINK
    Get-PurviewConnection
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId,

        [switch]$Visible,

        [ValidateRange(30, 1800)]
        [int]$TimeoutSeconds,

        [string]$BrowserPath,

        [string]$ProfilePath,

        [string]$UserAgent
    )

    return Connect-PurviewPortal -SSO @PSBoundParameters
}
