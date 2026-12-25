function Invoke-PurviewPortalRequest {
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

        [hashtable]$ValidationHeaders,

        [hashtable]$ConnectionGuard,

        [switch]$SkipConnectionRefresh,

        [switch]$RawResponse,

        [ValidateRange(1, [int]::MaxValue)]
        [int]$ConnectionTimeoutSeconds,

        [ValidateRange(1, [int]::MaxValue)]
        [int]$OperationTimeoutSeconds,

        [switch]$RequireJsonObject,

        [switch]$CallerHandlesHttpRetry
    )

    $resolvedSession = if ($WebSession) { $WebSession } else { $script:purviewPortalSession }
    if (-not $resolvedSession) {
        $ErrorActionPreference = 'Stop'
        throw 'No Purview portal session is available. Run Connect-PurviewPortal first or provide -WebSession.'
    }

    $usesActiveSession = [object]::ReferenceEquals($resolvedSession, $script:purviewPortalSession)
    if (-not $ConnectionGuard) {
        $ConnectionGuard = @{ Epoch = $script:purviewDisconnectEpoch }
        if ($usesActiveSession) {
            $ConnectionGuard.ConnectionRevision = $script:purviewConnectionRevision
        }
    }
    Assert-PurviewConnectionNotDisconnected @connectionGuard

    $requestUri = if ($PSCmdlet.ParameterSetName -eq 'Uri') {
        $Uri
    }
    elseif ($Path.StartsWith('/')) {
        'https://purview.microsoft.com{0}' -f $Path
    }
    else {
        'https://purview.microsoft.com/{0}' -f $Path
    }

    $queryTenant = Get-PurviewRequestTenantQuery -RequestUri $requestUri -TenantId $TenantId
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

    if ($ValidationHeaders) {
        $mergedHeaders = Get-PurviewPortalContextHeaders -Mode Portal -ClientVersion $ValidationHeaders['client-version']
        foreach ($entry in $ValidationHeaders.GetEnumerator()) {
            $mergedHeaders[$entry.Key] = $entry.Value
        }
    }
    else {
        $mergedHeaders = Get-PurviewPortalContextHeaders -Mode Portal -UseActiveSession:$usesActiveSession
        if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
            $mergedHeaders['tenantid'] = $TenantId
            $mergedHeaders['x-tid'] = $TenantId
        }
    }
    if ($Headers) {
        foreach ($entry in $Headers.GetEnumerator()) {
            $mergedHeaders[$entry.Key] = $entry.Value
        }
    }

    if (-not $mergedHeaders.ContainsKey('request-id')) {
        $mergedHeaders['request-id'] = '|{0}.{1}' -f ([guid]::NewGuid().ToString('N')), ([guid]::NewGuid().ToString('N'))
    }

    if ($usesActiveSession -and -not $mergedHeaders.ContainsKey('x-clientpkgversion') -and $script:purviewPortalConnection -and $script:purviewPortalConnection.PSObject.Properties['ClientPackageVersion']) {
        $mergedHeaders['x-clientpkgversion'] = [string]$script:purviewPortalConnection.ClientPackageVersion
    }

    if (-not $mergedHeaders.ContainsKey('x-xsrf-token')) {
        $xsrfCookie = Find-PurviewSessionCookie -WebSession $resolvedSession -Name 'XSRF-TOKEN' -EnsurePurviewHost
        if ($xsrfCookie -and -not [string]::IsNullOrWhiteSpace([string]$xsrfCookie.Value)) {
            $mergedHeaders['x-xsrf-token'] = [uri]::UnescapeDataString([string]$xsrfCookie.Value)
        }
    }

    $invokeParams = @{
        Uri         = $requestUri
        Method      = $Method
        WebSession  = $resolvedSession
        Headers     = $mergedHeaders
        ErrorAction = 'Ignore'
        SkipHttpErrorCheck = $true
    }

    if ($PSBoundParameters.ContainsKey('ConnectionTimeoutSeconds')) {
        $invokeParams.ConnectionTimeoutSeconds = $ConnectionTimeoutSeconds
    }
    if ($PSBoundParameters.ContainsKey('OperationTimeoutSeconds')) {
        $invokeParams.OperationTimeoutSeconds = $OperationTimeoutSeconds
    }

    if ($CallerHandlesHttpRetry) {
        $invokeParams.MaximumRetryCount = 0
    }

    Set-PurviewWebRequestBody -Request $invokeParams -Options $PSBoundParameters

    $response = $null
    $statusCode = $null
    Assert-PurviewConnectionNotDisconnected @connectionGuard
    try {
        $response = Invoke-PurviewSessionWebRequest -Request $invokeParams
        $statusCode = $response.StatusCode
    }
    catch {
        $exception = $_.Exception
        Remove-PurviewRequestErrorRecord -Record $_
        if ($exception -is [Microsoft.PowerShell.Commands.HttpResponseException]) {
            $statusCode = $exception.Response.StatusCode
        }
        elseif ($exception -is [System.Net.Http.HttpRequestException] -and $exception.PSObject.Properties['StatusCode']) {
            $statusCode = $exception.StatusCode
        }
    }

    Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
    if ($null -eq $response -or ($null -ne $statusCode -and [int]$statusCode -notin 200..299)) {
        $message = "Purview portal request failed for $Method."
        if ($statusCode -ge 100 -and $statusCode -le 599) {
            $message += " HTTP $([int]$statusCode)."
        }
        $failure = [InvalidOperationException]::new($message)
        if ($null -ne $statusCode) {
            $failure.Data['StatusCode'] = [int]$statusCode
        }
        throw $failure
    }

    if ($RawResponse -and -not $ValidationHeaders) {
        return $response
    }

    $content = $response.Content
    $contentType = [string]$response.Headers['Content-Type']
    Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
    if ((Test-PurviewUnexpectedHtmlResponse -Content $content) -or
        ($ValidationHeaders -and $contentType -match '^\s*text/html(?:\s*;|\s*$)')) {
        throw "Purview portal request returned HTML instead of the expected payload for $Method."
    }

    if ($RawResponse) {
        return $response
    }

    # A singleton JSON array normally unrolls in the PowerShell pipeline.
    # Validate the original shape here for the targeted SSO broker only.
    if ($RequireJsonObject) {
        if ([int]$response.StatusCode -notin 200..299 -or $contentType -notmatch 'json') {
            throw 'Expected a successful JSON response.'
        }
        # JsonDocument rejects comments and trailing commas by default. Validate
        # decoded names before PowerShell can collapse duplicate properties.
        $options = [System.Text.Json.JsonDocumentOptions]::new()
        $options.MaxDepth = 50
        $document = [System.Text.Json.JsonDocument]::Parse([string]$content, $options)
        try {
            if ($document.RootElement.ValueKind -ne [System.Text.Json.JsonValueKind]::Object) {
                throw 'Expected a JSON object.'
            }
            Assert-PurviewJsonMemberName -Element $document.RootElement
        }
        finally { $document.Dispose() }
        $result = ConvertFrom-Json -InputObject $content -Depth 50 -NoEnumerate -ErrorAction Stop
        Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
        return $result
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

    Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
    return $result
}

function Assert-PurviewJsonMemberName {
    param([System.Text.Json.JsonElement]$Element)

    if ($Element.ValueKind -eq [System.Text.Json.JsonValueKind]::Object) {
        $names = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($property in $Element.EnumerateObject()) {
            if (-not $names.Add($property.Name)) { throw 'Ambiguous JSON property names.' }
            Assert-PurviewJsonMemberName -Element $property.Value
        }
    }
    elseif ($Element.ValueKind -eq [System.Text.Json.JsonValueKind]::Array) {
        foreach ($item in $Element.EnumerateArray()) {
            Assert-PurviewJsonMemberName -Element $item
        }
    }
}
