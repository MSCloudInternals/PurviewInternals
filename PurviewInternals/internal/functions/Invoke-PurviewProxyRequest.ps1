function Invoke-PurviewProxyRequest {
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

        $Body,

        [string]$ContentType,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [switch]$SkipConnectionRefresh,

        [switch]$RawResponse
    )

    $resolvedSession = if ($WebSession) { $WebSession } else { $script:purviewPortalSession }
    if (-not $resolvedSession) {
        throw 'No Purview portal session is available. Run Connect-PurviewPortal first or provide -WebSession.'
    }

    if (-not $SkipConnectionRefresh -and $resolvedSession -eq $script:purviewPortalSession -and (Test-PurviewConnectionRefreshRequired -WebSession $resolvedSession)) {
        $null = Update-PurviewConnectionSettings
    }

    $resolvedPath = if ($PSCmdlet.ParameterSetName -eq 'Uri') {
        $null
    }
    else {
        $trimmedPath = $Path.Trim()
        if ($trimmedPath -match '^https?://') {
            $null
        }
        elseif ($trimmedPath.StartsWith('/apiproxy/')) {
            $trimmedPath
        }
        elseif ($trimmedPath.StartsWith('apiproxy/')) {
            "/$trimmedPath"
        }
        elseif ($trimmedPath.StartsWith('/')) {
            "/apiproxy$trimmedPath"
        }
        else {
            "/apiproxy/$trimmedPath"
        }
    }

    $requestUri = if ($PSCmdlet.ParameterSetName -eq 'Uri') {
        $Uri
    }
    elseif ($trimmedPath -match '^https?://') {
        $trimmedPath
    }
    elseif ($resolvedPath.StartsWith('/')) {
        'https://purview.microsoft.com{0}' -f $resolvedPath
    }
    else {
        'https://purview.microsoft.com/{0}' -f $resolvedPath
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

    if ($resolvedTenantId -and $requestUri -match '/apiproxy/di/' -and $requestUri -notmatch '(^|[?&])tenantid=') {
        $separator = if ($requestUri.Contains('?')) { '&' } else { '?' }
        $requestUri = '{0}{1}tenantid={2}' -f $requestUri, $separator, [uri]::EscapeDataString($resolvedTenantId)
    }

    $mergedHeaders = @{}
    foreach ($entry in @((Get-PurviewPortalContextHeaders -Mode Proxy -TenantId $resolvedTenantId).GetEnumerator())) {
        $mergedHeaders[$entry.Key] = $entry.Value
    }
    if ($script:purviewPortalHeaders) {
        foreach ($entry in @($script:purviewPortalHeaders.GetEnumerator())) {
            $mergedHeaders[$entry.Key] = $entry.Value
        }
    }
    if ($Headers) {
        foreach ($entry in @($Headers.GetEnumerator())) {
            $mergedHeaders[$entry.Key] = $entry.Value
        }
    }

    $invokeParams = @{
        Uri         = $requestUri
        Method      = $Method
        WebSession  = $resolvedSession
        Headers     = $mergedHeaders
        ErrorAction = 'Stop'
    }
    if ($mergedHeaders['x-ms-continuationtoken']) {
        # Keep the audit continuation token out of the web cmdlet's debug stream.
        $invokeParams.Debug = $false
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
        throw "Purview apiproxy request failed for $Method $requestUri. $($_.Exception.Message)"
    }

    if ($RawResponse) {
        return $response
    }

    if (Test-PurviewUnexpectedHtmlResponse -Content $response.Content) {
        throw "Purview apiproxy request returned HTML instead of the expected payload for $Method $requestUri."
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
