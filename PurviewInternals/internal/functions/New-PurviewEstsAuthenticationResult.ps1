function New-PurviewEstsAuthenticationResult {
    <#
    .SYNOPSIS
        Creates a normalized ESTS authentication result object.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an in-memory result object only.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$EstsAuthCookieValue
    )

    [pscustomobject]@{
        EstsAuthCookieValue = $EstsAuthCookieValue
        WebSession          = $WebSession
    }
}
