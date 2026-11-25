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

        [switch]$RawResponse
    )

    $disconnectEpoch = $script:purviewDisconnectEpoch
    $requestUri = if ($PSCmdlet.ParameterSetName -eq 'Uri') {
        $Uri
    }
    elseif ($Path -match '^https?://') {
        $Path
    }
    elseif ($Path.StartsWith('/')) {
        'https://api.purview-service.microsoft.com{0}' -f $Path
    }
    else {
        'https://api.purview-service.microsoft.com/{0}' -f $Path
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

    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch
    $accessToken = Get-PurviewAccessToken -Resource $Resource -ServiceType $ServiceType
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
        Uri         = $requestUri
        Method      = $Method
        Headers     = $mergedHeaders
        ErrorAction = 'Stop'
    }

    if ($PSBoundParameters.ContainsKey('Body')) {
        if ($PSBoundParameters.ContainsKey('ContentType')) {
            $invokeParams.ContentType = $ContentType
            $invokeParams.Body = $Body
        }
        elseif ($Body -is [string]) {
            $invokeParams.ContentType = 'application/json'
            $invokeParams.Body = $Body
        }
        else {
            $invokeParams.ContentType = 'application/json'
            $invokeParams.Body = $Body | ConvertTo-Json -Depth 20
        }
    }

    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch
    try {
        $response = Invoke-WebRequest @invokeParams
    }
    catch {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -AfterDispatch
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

    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -AfterDispatch
    if ($RawResponse) {
        return $response
    }

    $content = $response.Content
    $contentType = [string]$response.Headers['Content-Type']
    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -AfterDispatch
    if (Test-PurviewUnexpectedHtmlResponse -Content $content) {
        throw "Purview service request returned HTML instead of the expected payload for $Method $requestUri."
    }

    $result = $content
    if ($contentType -match 'json' -and -not [string]::IsNullOrWhiteSpace($content)) {
        try {
            $result = $content | ConvertFrom-Json -Depth 50
        }
        catch {
            $result = $content
        }
    }

    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -AfterDispatch
    return $result
}
