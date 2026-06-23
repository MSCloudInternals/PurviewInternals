function Get-PurviewSpaAuthCode {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $response = Invoke-PurviewPortalRequest -Path '/api/Auth/getSpaAuthCode'
    return [pscustomobject]@{
        Value = [string]$response
    }
}
