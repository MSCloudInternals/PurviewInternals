function Invoke-PurviewServiceRequest {
    [CmdletBinding(DefaultParameterSetName = 'Path')]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Path')]
        [string]$Path,

        [Parameter(Mandatory, ParameterSetName = 'Uri')]
        [string]$Uri,

        [ValidateSet('Get', 'Post', 'Put', 'Patch', 'Delete')]
        [string]$Method = 'Get',

        [hashtable]$Headers,

        [string]$TenantId,

        [string]$Resource = 'https://api.purview-service.microsoft.com/',

        [string]$ServiceType = '73c2949e-da2d-457a-9607-fcc665198967',

        $Body,

        [string]$ContentType,

        [switch]$PreserveJsonArray,

        [switch]$RawResponse
    )

    $guard = Get-PurviewConnectionRevisionGuard
    $requestUri = if ($PSCmdlet.ParameterSetName -eq 'Uri') {
        $Uri
    }
    elseif ($Path -match '^[a-z][a-z0-9+.-]*:' -or $Path.StartsWith('//')) {
        $Path
    }
    else {
        'https://api.purview-service.microsoft.com/{0}' -f $Path.TrimStart('/')
    }

    # Reject ambiguous authority syntax before URI normalization or token acquisition.
    $destination = $null
    if ($requestUri -notmatch '^https://api\.purview-service\.microsoft\.com(?::443)?(?:[/?]|\z)' -or
        $requestUri -match '[\\#\s\p{Cc}]' -or
        -not [uri]::TryCreate($requestUri, [UriKind]::Absolute, [ref]$destination) -or
        $destination.Scheme -ne 'https' -or -not $destination.IdnHost.Equals('api.purview-service.microsoft.com', [StringComparison]::OrdinalIgnoreCase) -or
        $destination.Port -ne 443 -or $destination.UserInfo -or ($Headers -and $Headers.Keys -contains 'Host')) {
        throw 'Invalid Purview service destination.'
    }

    $resolvedTenantId = if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
        $TenantId
    }
    elseif ($script:purviewPortalConnection -and $script:purviewPortalConnection.PSObject.Properties['TenantId']) {
        [string]$script:purviewPortalConnection.TenantId
    }
    else {
        $null
    }

    Assert-PurviewConnectionNotDisconnected @guard
    $accessToken = Get-PurviewAccessToken -Resource $Resource -ServiceType $ServiceType
    Assert-PurviewConnectionNotDisconnected @guard
    if ($null -eq $accessToken -or [string]::IsNullOrWhiteSpace([string]$accessToken.AccessToken)) {
        throw 'Purview did not return an access token for the service request.'
    }
    $mergedHeaders = @{
        Accept        = 'application/json, text/plain, */*'
        Authorization = "Bearer $($accessToken.AccessToken)"
        Referer       = 'https://purview.microsoft.com/'
        'x-ms-client-name' = 'PurviewPortal'
    }

    if (-not [string]::IsNullOrWhiteSpace($ServiceType)) {
        $mergedHeaders['x-servicetype'] = $ServiceType
    }

    if (-not [string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        $mergedHeaders['x-tid'] = $resolvedTenantId
    }

    if ($Headers) {
        foreach ($entry in @($Headers.GetEnumerator())) {
            $mergedHeaders[$entry.Key] = $entry.Value
        }
    }

    $invokeParams = @{
        Uri                = $requestUri
        Method             = $Method
        Headers            = $mergedHeaders
        MaximumRedirection = 0
        ErrorAction        = 'Stop'
    }

    Set-PurviewWebRequestBody -Request $invokeParams -Options $PSBoundParameters

    Assert-PurviewConnectionNotDisconnected @guard
    try {
        $response = Invoke-WebRequest @invokeParams
    }
    catch {
        Remove-PurviewRequestErrorRecord -Record $_
        Assert-PurviewConnectionNotDisconnected @guard -AfterDispatch
        $statusCode = if ($_.Exception.PSObject.Properties['Response'] -and
            $null -ne $_.Exception.Response -and $_.Exception.Response.PSObject.Properties['StatusCode']) {
            $_.Exception.Response.StatusCode
        }
        $message = "Purview service request failed for $Method."
        if (($statusCode -is [int] -or $statusCode -is [System.Net.HttpStatusCode]) -and
            [int]$statusCode -ge 100 -and [int]$statusCode -le 599) {
            $message += " HTTP $([int]$statusCode)."
        }
        throw $message
    }

    Assert-PurviewConnectionNotDisconnected @guard -AfterDispatch
    if ([int]$response.StatusCode -ge 300 -and [int]$response.StatusCode -lt 400) {
        throw 'Purview service request rejected a redirect.'
    }
    if ($RawResponse) {
        return $response
    }

    $content = $response.Content
    $contentType = [string]$response.Headers['Content-Type']
    Assert-PurviewConnectionNotDisconnected @guard -AfterDispatch
    if (Test-PurviewUnexpectedHtmlResponse -Content $content) {
        throw "Purview service request returned HTML instead of the expected payload for $Method."
    }

    $result = $content
    if ($contentType -match 'json' -and -not [string]::IsNullOrWhiteSpace($content)) {
        try {
            $result = $content | ConvertFrom-Json -Depth 50 -NoEnumerate:$PreserveJsonArray
        }
        catch {
            Remove-PurviewRequestErrorRecord -Record $_
            $result = $content
        }
    }

    Assert-PurviewConnectionNotDisconnected @guard -AfterDispatch
    if ($PreserveJsonArray -and $result -is [array]) {
        return ,$result
    }
    return $result
}
