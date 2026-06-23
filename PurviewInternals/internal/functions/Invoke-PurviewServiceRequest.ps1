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

    $accessToken = Get-PurviewAccessToken -Resource $Resource -ServiceType $ServiceType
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

    try {
        $response = Invoke-WebRequest @invokeParams
    }
    catch {
        throw "Purview service request failed for $Method $requestUri. $($_.Exception.Message)"
    }

    if ($RawResponse) {
        return $response
    }

    if (Test-PurviewUnexpectedHtmlResponse -Content $response.Content) {
        throw "Purview service request returned HTML instead of the expected payload for $Method $requestUri."
    }

    $contentType = [string]$response.Headers['Content-Type']
    if ($contentType -match 'json' -and -not [string]::IsNullOrWhiteSpace($response.Content)) {
        try {
            return $response.Content | ConvertFrom-Json -Depth 50
        }
        catch {
            return $response.Content
        }
    }

    return $response.Content
}
