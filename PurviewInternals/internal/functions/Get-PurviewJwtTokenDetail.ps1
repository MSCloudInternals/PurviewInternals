function ConvertFrom-PurviewBase64UrlSegment {
    [CmdletBinding()]
    [OutputType([byte[]])]
    param(
        [Parameter(Mandatory)]
        [string]$Segment
    )

    $normalizedSegment = $Segment.Replace('-', '+').Replace('_', '/')
    switch ($normalizedSegment.Length % 4) {
        2 { $normalizedSegment += '==' }
        3 { $normalizedSegment += '=' }
    }

    return [Convert]::FromBase64String($normalizedSegment)
}

function Get-PurviewJwtTokenDetail {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$AccessToken
    )

    $segments = $AccessToken.Split('.')
    if ($segments.Count -lt 2) {
        throw 'The supplied access token is not a valid JWT.'
    }

    $header = [System.Text.Encoding]::UTF8.GetString((ConvertFrom-PurviewBase64UrlSegment -Segment $segments[0])) | ConvertFrom-Json -Depth 10
    $payload = [System.Text.Encoding]::UTF8.GetString((ConvertFrom-PurviewBase64UrlSegment -Segment $segments[1])) | ConvertFrom-Json -Depth 20

    $expiresOnUtc = $null
    if ($payload.PSObject.Properties.Name -contains 'exp' -and $payload.exp) {
        $expiresOnUtc = [DateTimeOffset]::FromUnixTimeSeconds([long]$payload.exp).UtcDateTime
    }

    return [pscustomobject]@{
        Header       = $header
        Payload      = $payload
        TenantId     = $payload.tid
        Audience     = $payload.aud
        Username     = @($payload.preferred_username, $payload.upn, $payload.unique_name | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -First 1)
        ExpiresOnUtc = $expiresOnUtc
    }
}
