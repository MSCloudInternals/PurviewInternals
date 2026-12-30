function Invoke-PurviewProxyRequest {
    [CmdletBinding(DefaultParameterSetName = 'Path')]
    [OutputType([object], [object[]])]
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

        [guid]$AuditEventRequestId,

        [string]$ExpectedProxyGetUri,

        [switch]$RawResponse,

        [switch]$PreserveJsonArray,

        [switch]$PreserveJsonDateStrings,

        [string]$OpaqueJsonProperty,

        [switch]$JsonAsHashtable,

        [switch]$PreserveJsonNames,

        [switch]$ValidateJsonMemberNames,

        [ref]$ParsedJsonContent,

        [switch]$RequireHttp200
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

    # Graph continuation queries are opaque and cannot select the routing tenant.
    $queryTenant = if (-not $GraphContinuation) {
        Get-PurviewRequestTenantQuery -RequestUri $requestUri -TenantId $TenantId
    }
    if ($queryTenant) {
        $TenantId = $queryTenant
    }

    if ($usesActiveSession -and -not $SkipConnectionRefresh) {
        $refreshRequired = Test-PurviewConnectionRefreshRequired -WebSession $resolvedSession
        Assert-PurviewConnectionNotDisconnected @connectionGuard
        if ($refreshRequired) {
            $null = Update-PurviewConnectionSettings
        }
    }

    $mergedHeaders = Get-PurviewPortalContextHeaders -Mode Proxy -UseActiveSession:$usesActiveSession
    if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
        $mergedHeaders['tenantid'] = $TenantId
        $mergedHeaders['x-tid'] = $TenantId
    }
    $resolvedTenantId = $mergedHeaders['tenantid']
    if ($resolvedTenantId -and -not $queryTenant -and ([uri]$requestUri).AbsolutePath -match '^/apiproxy/di/') {
        $parts = $requestUri.Split('#', 2)
        $separator = if ($parts[0].Contains('?')) { '&' } else { '?' }
        $parts[0] = '{0}{1}{2}={3}' -f $parts[0], $separator, $TenantQueryParameterName, [uri]::EscapeDataString($resolvedTenantId)
        $requestUri = $parts -join '#'
    }

    if ($Headers) {
        foreach ($entry in @($Headers.GetEnumerator())) {
            $mergedHeaders[$entry.Key] = $entry.Value
        }
    }

    $proxyUri = [uri]$requestUri
    $isPurviewOrigin = $proxyUri.Scheme -eq 'https' -and $proxyUri.Host -eq 'purview.microsoft.com' -and
        $proxyUri.Port -eq 443 -and -not $proxyUri.UserInfo
    $excludedHeaders = @()
    if (-not $isPurviewOrigin) {
        $mergedHeaders.Remove('x-xsrf-token')
        $excludedHeaders = @('x-xsrf-token')
    }

    $invokeParams = @{
        Uri         = $requestUri
        Method      = $Method
        WebSession  = $resolvedSession
        Headers     = $mergedHeaders
        ErrorAction = 'Ignore'
        Debug       = $false
        SkipHttpErrorCheck = $true
        MaximumRedirection = 0
        MaximumRetryCount = 0
    }
    $hasAuditContinuation = [bool]$mergedHeaders['x-ms-continuationtoken']
    $continuationSession = $null
    if ($PSBoundParameters.ContainsKey('AuditEventRequestId')) {
        # Bind the registered request ID to the full destination, including the fixed query.
        $excludedHeaders += 'x-ms-continuationtoken'
        $expectedUri = "https://purview.microsoft.com/apiproxy/adtsch/auditrecords/$($AuditEventRequestId.ToString('D'))?pageSize=150"
        if ($AuditEventRequestId -eq [guid]::Empty -or $Method -ne 'Get' -or
            $PSCmdlet.ParameterSetName -ne 'Path' -or -not $requestUri.Equals($expectedUri, [StringComparison]::Ordinal)) {
            throw 'Unexpected audit event destination.'
        }
    }
    elseif ($hasAuditContinuation) {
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
        $continuationSession = Copy-PurviewSessionForSingleAttempt -WebSession $resolvedSession
        $invokeParams.WebSession = $continuationSession
        # With redirects disabled, handle a downgrade as an HTTP status.
        $invokeParams.AllowInsecureRedirect = $true
    }
    elseif ($isPurviewOrigin) {
        $sessionDefaults = Get-PurviewSessionDefault -WebSession $resolvedSession
        $hasDefaultXsrf = -not $sessionDefaults.Shared -and 'x-xsrf-token' -in $sessionDefaults.Headers.psbase.Keys
        if (-not $mergedHeaders.ContainsKey('x-xsrf-token') -and -not $hasDefaultXsrf) {
            $xsrfCookie = Find-PurviewSessionCookie -WebSession $resolvedSession -Name 'XSRF-TOKEN' -EnsurePurviewHost
            if ($xsrfCookie -and $xsrfCookie.Value -notmatch '%(?![a-fA-F0-9]{2})') {
                $xsrfToken = [uri]::UnescapeDataString([string]$xsrfCookie.Value)
                if (-not [string]::IsNullOrWhiteSpace($xsrfToken) -and $xsrfToken -notmatch '[\x00-\x1f\x7f]') {
                    $mergedHeaders['x-xsrf-token'] = $xsrfToken
                }
            }
        }
    }

    Set-PurviewWebRequestBody -Request $invokeParams -Options $PSBoundParameters

    $response = $null
    $dispatchStarted = $false
    $statusCode = $null
    try {
        Assert-PurviewConnectionNotDisconnected @connectionGuard
        if ($usesActiveSession -and $PSBoundParameters.ContainsKey('AuditEventRequestId')) {
            # A refresh during request preparation must not invalidate the verified read.
            $connectionGuard.ConnectionTenantId = $TenantId
            Assert-PurviewAuditReadConnection -Guard $connectionGuard -Session $resolvedSession
        }
        if ($PSBoundParameters.ContainsKey('ExpectedProxyGetUri')) {
            # Continuations use the isolated single-attempt copy, never another session.
            $expectedSession = $continuationSession ?? $resolvedSession
            if (!$usesActiveSession -or ![object]::ReferenceEquals($resolvedSession, $script:purviewPortalSession) -or
                ![object]::ReferenceEquals($invokeParams.WebSession, $expectedSession) -or
                $invokeParams.Method -ne 'GET' -or $invokeParams.ContainsKey('Body') -or
                ![string]::Equals($invokeParams.Uri, $ExpectedProxyGetUri, [StringComparison]::Ordinal)) {
                throw 'Unexpected prepared proxy read destination or connection.'
            }
        }
        $dispatchStarted = $true
        $response = Invoke-PurviewSessionWebRequest -Request $invokeParams -ExcludeDefaultHeaders $excludedHeaders
        $statusCode = $response.StatusCode
        if ($null -eq $response -or ($RequireHttp200 -and $statusCode -ne 200) -or
            ($null -eq $statusCode -and ($hasAuditContinuation -or $GraphContinuation)) -or
            ($null -ne $statusCode -and ($statusCode -lt 200 -or $statusCode -ge 300))) {
            throw 'Purview did not return a successful proxy response.'
        }
    }
    catch {
        if ($_.Exception -is [Microsoft.PowerShell.Commands.HttpResponseException]) {
            $statusCode = [int]$_.Exception.Response.StatusCode
        }
        Remove-PurviewRequestErrorRecord -Record $_
        Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch:$dispatchStarted
        if ($hasAuditContinuation) {
            $message = 'Purview audit continuation failed. Run Connect-PurviewPortal to reconnect and retry from the first page.'
            if ($statusCode -ge 100 -and $statusCode -le 599) {
                $message += " HTTP $statusCode."
            }
            throw $message
        }
        if ($GraphContinuation) {
            throw 'Purview Graph continuation request failed.'
        }
        $message = "Purview apiproxy request failed for $Method."
        if ($statusCode -ge 100 -and $statusCode -le 599) {
            $message += " HTTP $statusCode."
        }
        throw $message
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
        throw "Purview apiproxy request returned HTML instead of the expected payload for $Method."
    }

    $result = $content
    $jsonParsed = $false
    if (($contentType -match 'json' -or $ValidateJsonMemberNames) -and -not [string]::IsNullOrWhiteSpace($content)) {
        try {
            if ($ValidateJsonMemberNames) {
                Assert-PurviewJsonDocument -Json ([string]$content)
            }
            $dateKind = if ($PreserveJsonDateStrings) { 'String' } else { 'Default' }
            $result = $content | ConvertFrom-Json -Depth 50 -NoEnumerate:$PreserveJsonArray -DateKind $dateKind -AsHashtable:$JsonAsHashtable -ErrorAction Stop
            if ($PreserveJsonNames) {
                Restore-PurviewJsonName -Record $result -Json $content -Depth 50
            }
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
            Remove-PurviewRequestErrorRecord -Record $_
            if ($ValidateJsonMemberNames) {
                throw 'Purview apiproxy returned an invalid JSON response.'
            }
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
