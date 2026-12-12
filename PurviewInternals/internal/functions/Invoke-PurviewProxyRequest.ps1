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

        [ValidateSet('tenantid', 'tenantId', IgnoreCase = $false)]
        [string]$TenantQueryParameterName = 'tenantid',

        $Body,

        [string]$ContentType,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [switch]$SkipConnectionRefresh,

        [switch]$GraphContinuation,

        [switch]$RawResponse,

        [switch]$PreserveJsonArray,

        [switch]$PreserveJsonDateStrings,

        [string]$OpaqueJsonProperty,

        [ref]$ParsedJsonContent
    )

    $resolvedSession = if ($WebSession) { $WebSession } else { $script:purviewPortalSession }
    if (-not $resolvedSession) {
        $ErrorActionPreference = 'Stop'
        throw 'No Purview portal session is available. Run Connect-PurviewPortal first or provide -WebSession.'
    }

    $usesActiveSession = [object]::ReferenceEquals($resolvedSession, $script:purviewPortalSession)
    $connectionGuard = @{ Epoch = $script:purviewDisconnectEpoch }
    if ($usesActiveSession) {
        $connectionGuard.ConnectionRevision = $script:purviewConnectionRevision
    }

    if ($usesActiveSession -and -not $SkipConnectionRefresh) {
        $refreshRequired = Test-PurviewConnectionRefreshRequired -WebSession $resolvedSession
        Assert-PurviewConnectionNotDisconnected @connectionGuard
        if ($refreshRequired) {
            $null = Update-PurviewConnectionSettings
        }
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

    if ($resolvedTenantId -and ([uri]$requestUri).AbsolutePath -match '^/apiproxy/di/' -and
        $requestUri -notmatch '(^|[?&])tenantid=') {
        $separator = if ($requestUri.Contains('?')) { '&' } else { '?' }
        $requestUri = '{0}{1}{2}={3}' -f $requestUri, $separator, $TenantQueryParameterName, [uri]::EscapeDataString($resolvedTenantId)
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
    if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
        $mergedHeaders['tenantid'] = $resolvedTenantId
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
        WebSession  = $resolvedSession
        Headers     = $mergedHeaders
        ErrorAction = 'Stop'
    }
    $hasAuditContinuation = [bool]$mergedHeaders['x-ms-continuationtoken']
    $continuationSession = $null
    if ($hasAuditContinuation) {
        $ErrorActionPreference = 'Stop'
        $continuationUri = $null
        if (
            $Method -ne 'Get' -or
            -not [uri]::TryCreate($requestUri, [System.UriKind]::Absolute, [ref]$continuationUri) -or
            $continuationUri.Scheme -ne 'https' -or
            $continuationUri.Host -ne 'purview.microsoft.com' -or
            $continuationUri.Port -ne 443 -or
            $continuationUri.UserInfo -or
            $continuationUri.AbsolutePath -ne '/apiproxy/adtsch/AuditLogSearch'
        ) {
            throw 'A Purview audit continuation token may only be sent to the Purview audit history endpoint.'
        }
    }

    if ($hasAuditContinuation -or $GraphContinuation) {
        # The web cmdlet stores headers and redirect settings on its session.
        $continuationSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
        $continuationSession.Cookies = $resolvedSession.Cookies
        $continuationSession.UserAgent = $resolvedSession.UserAgent
        $continuationSession.Proxy = $resolvedSession.Proxy
        $continuationSession.Credentials = $resolvedSession.Credentials
        $continuationSession.UseDefaultCredentials = $resolvedSession.UseDefaultCredentials
        $continuationSession.Certificates = $resolvedSession.Certificates
        foreach ($key in $resolvedSession.Headers.Keys) {
            $continuationSession.Headers[$key] = $resolvedSession.Headers[$key]
        }
        $continuationSession.MaximumRedirection = 0
        $invokeParams.WebSession = $continuationSession
        $invokeParams.MaximumRedirection = 0
        $invokeParams.MaximumRetryCount = 0
        # With zero redirects, this switch only prevents a raw downgrade error before status handling.
        $invokeParams.AllowInsecureRedirect = $true
        $invokeParams.SkipHttpErrorCheck = $true
        $invokeParams.ErrorAction = 'Ignore'
        $invokeParams.Debug = $false
    }

    Set-PurviewWebRequestBody -Request $invokeParams -Options $PSBoundParameters

    $response = $null
    $dispatchStarted = $false
    try {
        Assert-PurviewConnectionNotDisconnected @connectionGuard
        $dispatchStarted = $true
        $response = Invoke-WebRequest @invokeParams
        if (($hasAuditContinuation -or $GraphContinuation) -and ([int]$response.StatusCode -lt 200 -or [int]$response.StatusCode -ge 300)) {
            throw 'Purview did not return a successful continuation response.'
        }
    }
    catch {
        Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch:$dispatchStarted
        if ($hasAuditContinuation) {
            $message = 'Purview audit continuation failed. Run Connect-PurviewPortal to reconnect and retry from the first page.'
            $statusCode = [int]$response.StatusCode
            if ($statusCode -ge 100 -and $statusCode -le 599) {
                $message += " HTTP $statusCode."
            }
            throw $message
        }
        if ($GraphContinuation) {
            throw 'Purview Graph continuation request failed.'
        }
        throw "Purview apiproxy request failed for $Method $requestUri. $($_.Exception.Message)"
    }
    finally {
        if ($continuationSession) {
            $continuationSession.Dispose()
        }
    }

    Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
    if ($RawResponse) {
        return $response
    }

    $content = $response.Content
    $contentType = [string]$response.Headers['Content-Type']
    Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
    if (Test-PurviewUnexpectedHtmlResponse -Content $content) {
        throw "Purview apiproxy request returned HTML instead of the expected payload for $Method $requestUri."
    }

    $result = $content
    $jsonParsed = $false
    if ($contentType -match 'json' -and -not [string]::IsNullOrWhiteSpace($content)) {
        try {
            $dateKind = if ($PreserveJsonDateStrings) { 'String' } else { 'Default' }
            $result = $content | ConvertFrom-Json -Depth 50 -NoEnumerate:$PreserveJsonArray -DateKind $dateKind
            if ($OpaqueJsonProperty -and $result.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject]) {
                $property = $result.PSObject.Properties[$OpaqueJsonProperty]
                # Recover only the opaque field if JSON date decoding changed its type.
                if ($property.Value -is [datetime] -or $property.Value -is [datetimeoffset]) {
                    $stringResult = ConvertFrom-Json -InputObject $content -Depth 50 -NoEnumerate -DateKind String -ErrorAction Stop
                    $property.Value = $stringResult.PSObject.Properties[$OpaqueJsonProperty].Value
                }
            }
            $jsonParsed = $true
        }
        catch {
            $result = $content
        }
    }

    Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
    if ($jsonParsed -and $ParsedJsonContent) {
        $ParsedJsonContent.Value = $content
    }

    # Keep empty arrays and single null elements distinct from a null response.
    if ($PreserveJsonArray -and $result -is [array]) {
        return ,$result
    }
    return $result
}
