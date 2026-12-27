function Get-PurviewSpaAuthCode {
    <#
    .SYNOPSIS
    Requests an authorization code from the current portal session.

    .EXAMPLE
    Get-PurviewSpaAuthCode | Out-Null

    Requests a code for the connected portal application and discards the sensitive result.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $response = Invoke-PurviewPortalRequest -Path '/api/Auth/getSpaAuthCode'
    return [pscustomobject]@{
        Value = [string]$response
    }
}
