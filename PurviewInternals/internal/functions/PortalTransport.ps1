function Assert-PurviewConnectionNotDisconnected {
    param(
        [object]$Epoch,

        [switch]$AfterDispatch,

        [object]$ConnectionRevision,

        [string]$ConnectionTenantId
    )

    if (-not [object]::ReferenceEquals($Epoch, $script:purviewDisconnectEpoch)) {
        $errorId = 'PurviewPortalDisconnected'
        $message = 'The Purview portal connection was disconnected during the operation.'
        if (-not $AfterDispatch) {
            $message += ' Run Connect-PurviewPortal to reconnect.'
        }
    }
    elseif (($PSBoundParameters.ContainsKey('ConnectionRevision') -and
            -not [object]::ReferenceEquals($ConnectionRevision, $script:purviewConnectionRevision)) -or
        ($PSBoundParameters.ContainsKey('ConnectionTenantId') -and
            -not [string]::Equals(($ConnectionTenantId ?? ''), ((Resolve-PurviewSessionTenantId) ?? ''), [StringComparison]::OrdinalIgnoreCase))) {
        $errorId = 'PurviewPortalConnectionChanged'
        $message = 'The active Purview portal connection changed during the operation.'
        if (-not $AfterDispatch) {
            $message += ' Review the change and run the command again.'
        }
    }
    else {
        return
    }

    if ($AfterDispatch) {
        $message += ' A request was already attempted. Check the outcome before retrying.'
    }

    $ErrorActionPreference = 'Stop'
    $errorRecord = [System.Management.Automation.ErrorRecord]::new(
        [OperationCanceledException]::new($message),
        $errorId, 'OperationStopped', $null
    )
    throw $errorRecord
}

function ConvertFrom-PurviewDateTimeValue {
    [OutputType([datetime])]
    param($Value)

    if ($Value -is [datetime]) {
        if ($Value.Kind -eq [DateTimeKind]::Unspecified) {
            return [datetime]::SpecifyKind($Value, [DateTimeKind]::Utc)
        }
        return $Value.ToUniversalTime()
    }
    if ($Value -isnot [string] -or $Value -match '\p{Cc}') {
        return $null
    }

    # TryParse fills missing calendar components from today. Require a complete date before parsing the time and offset.
    $text = $Value.Trim()
    $parsed = [datetime]::MinValue
    $culture = [Globalization.CultureInfo]::InvariantCulture
    $styles = [Globalization.DateTimeStyles]::AssumeUniversal -bor [Globalization.DateTimeStyles]::AdjustToUniversal
    if ($text -match '^\d{4}([/-])\d{1,2}\1\d{1,2}(?=$|[TZ\s])' -or
        $text -match '^\d{1,2}([/-])\d{1,2}\1\d{4}(?=$|[TZ\s])') {
        if ([datetime]::TryParse($text, $culture, $styles, [ref]$parsed)) {
            return $parsed
        }
    }
    elseif ([datetime]::TryParseExact($text, 'R', $culture, $styles, [ref]$parsed)) {
        return $parsed
    }
    return $null
}

function ConvertFrom-PurviewBooleanValue {
    [OutputType([bool])]
    param($Value)

    if ($Value -is [bool]) {
        return $Value
    }
    if ($Value -isnot [string] -or $Value -match '\p{Cc}') {
        return $null
    }

    $parsed = $false
    if ([bool]::TryParse($Value, [ref]$parsed)) {
        return $parsed
    }
    return $null
}

function ConvertFrom-PurviewIntegerValue {
    [OutputType([int])]
    param($Value)

    if ($Value -is [int]) {
        return $Value
    }
    if ($Value -is [string] -and $Value -match '\p{Cc}') {
        return $null
    }

    $parsed = 0
    if (($Value -is [string] -or $Value -is [long]) -and
        [int]::TryParse([string]$Value, [System.Globalization.NumberStyles]::Integer,
            [System.Globalization.CultureInfo]::InvariantCulture, [ref]$parsed)) {
        return $parsed
    }
    return $null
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

function Assert-PurviewJsonDocument {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Json,

        [int]$Depth = 50,

        [switch]$RequireObject
    )

    # Validate decoded names before PowerShell can collapse duplicate properties.
    $options = [System.Text.Json.JsonDocumentOptions]@{ MaxDepth = $Depth; AllowDuplicateProperties = $false }
    $document = [System.Text.Json.JsonDocument]::Parse($Json, $options)
    try {
        if ($RequireObject -and $document.RootElement.ValueKind -ne [System.Text.Json.JsonValueKind]::Object) {
            throw 'Expected a JSON object.'
        }
        Assert-PurviewJsonMemberName -Element $document.RootElement
    }
    finally {
        $document.Dispose()
    }
}

function Restore-PurviewJsonName {
    param([object]$Record, [string]$Json, [int]$Depth)

    # Use the original text only when automatic date conversion could have changed
    # a name. Keep genuine dates and the original envelope shape intact.
    if ($Json -notmatch '"(?:Name|DisplayName|Identity|Id|SearchId|CaseName)"\s*:\s*"\d{4}-\d{2}-\d{2}T') { return }
    $source = ConvertFrom-Json -InputObject $Json -DateKind String -Depth $Depth -NoEnumerate -ErrorAction Stop
    $restore = {
        param($item, $original)
        if ($item -is [array]) {
            for ($i = 0; $i -lt $item.Length; $i++) {
                & $restore $item[$i] $original[$i]
            }
        }
        elseif ($item.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject]) {
            foreach ($field in 'Name','DisplayName','Identity','Id','SearchId','CaseName') {
                if ($item.$field -is [datetime]) { $item.$field = $original.$field }
            }
            foreach ($field in 'value','ResultData') {
                if ($null -ne $item.$field) { & $restore $item.$field $original.$field }
            }
        }
    }
    & $restore $Record $source
}

function ConvertFrom-PurviewJsonValue {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [AllowNull()]
        [object]$Value
    )

    if ($null -eq $Value) {
        return $null
    }

    if ($Value -isnot [string]) {
        return $Value
    }

    $trimmedValue = $Value.Trim()
    if ([string]::IsNullOrWhiteSpace($trimmedValue)) {
        return $null
    }

    if (-not ($trimmedValue.StartsWith('{') -or $trimmedValue.StartsWith('['))) {
        return $Value
    }

    try {
        return $trimmedValue | ConvertFrom-Json -Depth 100 -ErrorAction Stop
    }
    catch {
        Remove-PurviewRequestErrorRecord -Record $_
        throw 'Failed to parse a Purview JSON value.'
    }
}

function ConvertTo-PurviewRequestJson {
    param(
        [object]$InputObject,

        [int]$Depth,

        [string]$Description
    )

    try {
        $json = ConvertTo-Json -InputObject $InputObject -Depth $Depth -Compress -ErrorAction Stop -WarningVariable jsonWarnings -WarningAction SilentlyContinue
    }
    catch {
        Remove-PurviewRequestErrorRecord -Record $_
        throw "Could not serialize $Description as JSON."
    }

    if ($jsonWarnings) {
        throw "Cannot serialize $Description because it exceeds the JSON depth limit of $Depth."
    }
    return $json
}

function Copy-PurviewJsonValue {
    param($Value)

    # Test the base object so wrapped scalars keep their native properties.
    if ($Value.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject]) {
        $copy = $Value.PSObject.Copy()
        foreach ($property in $copy.PSObject.Properties) {
            $property.Value = Copy-PurviewJsonValue -Value $property.Value
        }
        return $copy
    }

    if ($Value -is [array]) {
        $copy = $Value.Clone()
        for ($index = 0; $index -lt $copy.Length; $index++) {
            $copy[$index] = Copy-PurviewJsonValue -Value $copy[$index]
        }
        return ,$copy
    }

    return $Value
}

function Get-PurviewAdminApiErrorMessage {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [object]$Response
    )

    if ($null -eq $Response) {
        return $null
    }

    if ($Response -is [string]) {
        if (-not $Response.TrimStart().StartsWith('{')) {
            return $null
        }

        try {
            $parsed = ConvertFrom-Json -InputObject $Response -Depth 20 -ErrorAction SilentlyContinue -ErrorVariable parseErrors
        }
        catch {
            Remove-PurviewRequestErrorRecord -Record $_
            return $null
        }
        finally {
            foreach ($parseError in $parseErrors) {
                Remove-PurviewRequestErrorRecord -Record $parseError
            }
        }

        if ((Get-PurviewAdminApiErrorMessage -Response $parsed) -or $parsed.ResultStatus -in 'Failed', 'Failure', 'Error') {
            return 'Purview reported an error in an Admin API text response.'
        }
        return $null
    }

    if (-not [string]::IsNullOrWhiteSpace([string]$Response.error.message) -or
        -not [string]::IsNullOrWhiteSpace([string]$Response.error.code)) {
        return 'Purview reported an OData error.'
    }

    if ($Response.value -is [System.Collections.IList]) {
        foreach ($record in $Response.value) {
            $errorData = $record.ErrorData
            $hasErrorData = if ($errorData -is [System.Collections.ICollection]) {
                $errorData.Count -gt 0
            }
            elseif ($null -ne $errorData -and $errorData.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject]) {
                @($errorData.PSObject.Properties).Count -gt 0
            }
            else {
                -not [string]::IsNullOrWhiteSpace([string]$errorData)
            }
            if ($record.ResultStatus -in 'Failed', 'Failure', 'Error' -or
                -not [string]::IsNullOrWhiteSpace([string]$record.ErrorMessage) -or $hasErrorData) {
                return 'Purview reported an error in an Admin API result.'
            }
        }
    }

    if ($Response.PSObject.Properties.Name -contains 'ErrorData' -and $null -ne $Response.ErrorData) {
        if ($Response.ErrorData.PSObject.Properties.Name -contains 'ErrorMessage' -and -not [string]::IsNullOrWhiteSpace([string]$Response.ErrorData.ErrorMessage)) {
            return [string]$Response.ErrorData.ErrorMessage
        }

        if (-not [string]::IsNullOrWhiteSpace([string]$Response.ErrorData)) {
            return [string]$Response.ErrorData
        }
    }

    if ($Response.PSObject.Properties.Name -contains 'ErrorMessage' -and -not [string]::IsNullOrWhiteSpace([string]$Response.ErrorMessage)) {
        return [string]$Response.ErrorMessage
    }

    if ($Response.PSObject.Properties.Name -contains 'Message' -and
        $Response.PSObject.Properties.Name -contains 'ResultStatus' -and
        -not [string]::IsNullOrWhiteSpace([string]$Response.Message) -and
        [string]$Response.ResultStatus -notin @('Success', 'Succeeded', 'Ok')) {
        return [string]$Response.Message
    }

    return $null
}

function Get-PurviewDefaultUserAgent {
    [CmdletBinding()]
    [OutputType([string])]
    param()

    return 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/136.0.0.0 Safari/537.36 Edg/136.0.0.0'
}

function Get-PurviewPortalContextHeaders {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'ContextHeaders is a fixed internal helper name used throughout the module')]
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [ValidateSet('Portal', 'Proxy')]
        [string]$Mode = 'Portal',

        [switch]$UseActiveSession,

        [string]$ClientVersion,

        [string]$ClientPage = '/',

        [ValidateSet('visible', 'hidden')]
        [string]$TabVisibility = 'visible',

        [string]$RequestId = ([guid]::NewGuid().ToString())
    )

    $resolvedClientVersion = if (-not [string]::IsNullOrWhiteSpace($ClientVersion)) {
        $ClientVersion
    }
    elseif ($UseActiveSession -and $script:purviewPortalConnection -and $script:purviewPortalConnection.PSObject.Properties['ClientVersion']) {
        [string]$script:purviewPortalConnection.ClientVersion
    }
    else {
        '1.0.2774.1'
    }

    $headers = @{
        Accept              = 'application/json, text/plain, */*'
        Referer             = 'https://purview.microsoft.com/'
        'x-clientpage'      = $ClientPage
        'client-version'    = $resolvedClientVersion
        'x-tabvisible'      = $TabVisibility
        'client-request-id' = $RequestId
    }

    if ($Mode -eq 'Proxy') {
        $headers['client-type'] = 'purview'
        $headers['x-clientpkgversion'] = ''
    }

    if ($UseActiveSession) {
        $resolvedTenantId = Resolve-PurviewSessionTenantId
        if (-not [string]::IsNullOrWhiteSpace($resolvedTenantId)) {
            $headers['tenantid'] = $resolvedTenantId
            $headers['x-tid'] = $resolvedTenantId
        }
        if ($script:purviewPortalHeaders) {
            foreach ($entry in $script:purviewPortalHeaders.GetEnumerator()) {
                $headers[$entry.Key] = $entry.Value
            }
        }
    }

    return $headers
}

function Get-PurviewPortalRequestHeader {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string]$TenantId,

        [string]$RefererPath = '/',

        [string]$ClientPage = '/',

        [string]$RequestContext = 'appId=cid-v1:24b64180-172a-4f78-a057-708a336e0df1',

        [string]$ClientPackageVersion,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession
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

    if ($usesActiveSession -and -not $WebSession) {
        $refreshRequired = Test-PurviewConnectionRefreshRequired -WebSession $resolvedSession -RequireXsrfCookie
        Assert-PurviewConnectionNotDisconnected @connectionGuard
        if ($refreshRequired) {
            $null = Update-PurviewConnectionSettings
        }
    }

    $resolvedTenantId = Resolve-PurviewSessionTenantId -WebSession $resolvedSession -TenantId $TenantId

    $resolvedClientPackageVersion = if (-not [string]::IsNullOrWhiteSpace($ClientPackageVersion)) {
        $ClientPackageVersion
    }
    elseif ($script:purviewPortalConnection -and $script:purviewPortalConnection.PSObject.Properties['ClientPackageVersion']) {
        [string]$script:purviewPortalConnection.ClientPackageVersion
    }
    else {
        '1.1.722.14'
    }

    $xsrfCookie = Find-PurviewSessionCookie -WebSession $resolvedSession -Name 'XSRF-TOKEN' -EnsurePurviewHost
    if (-not $xsrfCookie -or [string]::IsNullOrWhiteSpace([string]$xsrfCookie.Value)) {
        throw 'The Purview portal session does not include the XSRF-TOKEN cookie required for this request.'
    }

    $headers = @{
        Accept               = 'application/json, text/plain, */*'
        Referer              = 'https://purview.microsoft.com{0}' -f $RefererPath
        'x-clientpage'       = $ClientPage
        'x-clientpkgversion' = $resolvedClientPackageVersion
        'x-tabvisible'       = 'visible'
        'request-context'    = $RequestContext
        'request-id'         = '|{0}.{1}' -f ([guid]::NewGuid().ToString('N')), ([guid]::NewGuid().ToString('N'))
        'x-xsrf-token'       = [uri]::UnescapeDataString([string]$xsrfCookie.Value)
    }

    if (-not [string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        $headers['x-tid'] = $resolvedTenantId
    }

    Assert-PurviewConnectionNotDisconnected @connectionGuard
    return $headers
}

function Get-PurviewRegisteredRoute {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Name
    )

    $registry = Get-PurviewSurfaceRegistryData
    $routeMatches = @($registry.routes | Where-Object name -eq $Name)

    if ($routeMatches.Count -eq 0) {
        throw "Purview route '$Name' was not found in the surface registry."
    }

    if ($routeMatches.Count -gt 1) {
        throw "Purview route '$Name' is defined more than once in the surface registry."
    }

    return $routeMatches[0]
}

function Get-PurviewRequestTenantQuery {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string]$RequestUri,
        [string]$TenantId
    )

    # Inspect the decoded query without re-encoding opaque values in the original URI.
    $parts = $RequestUri.Split('#', 2)[0].Split('?', 2)
    if ($parts.Count -lt 2) { return }

    $selector = $null
    foreach ($field in $parts[1].Split('&')) {
        $pair = $field.Split('=', 2)
        if ([System.Net.WebUtility]::UrlDecode($pair[0]) -ne 'tenantid') { continue }

        $value = [System.Net.WebUtility]::UrlDecode($pair[1])
        if ($selector -or [string]::IsNullOrWhiteSpace($value) -or $value -match '[\p{Cc}]' -or
            (-not [string]::IsNullOrWhiteSpace($TenantId) -and $value -ne $TenantId)) {
            throw 'Ambiguous or conflicting Purview tenant query selector.'
        }
        $selector = $value
    }
    return $selector
}

function Get-PurviewSafeFailureDetail {
    <#
    .SYNOPSIS
        Formats non-sensitive details from a failed portal or authentication operation.

    .DESCRIPTION
        Retains only recognized HTTP status, service code, or transport category. It never
        returns the original exception text, headers, request URL, or response body.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [System.Management.Automation.ErrorRecord]$ErrorRecord,

        [string]$Message,

        [nullable[int]]$HttpStatusCode,

        [string]$ServiceCode
    )

    if ($PSBoundParameters.ContainsKey('ServiceCode')) {
        if ($ServiceCode -match '\A-?[0-9]{1,8}\z') {
            return "Service error code: $ServiceCode."
        }
        return 'No recognized service error code was returned.'
    }

    $exception = $null
    if ($ErrorRecord) {
        $exception = $ErrorRecord.Exception
        $Message = $exception.Message

        if ($exception -is [Microsoft.PowerShell.Commands.HttpResponseException] -and $exception.Response) {
            $HttpStatusCode = [int]$exception.Response.StatusCode
        }
        elseif ($exception -is [System.Net.Http.HttpRequestException] -and $exception.PSObject.Properties['StatusCode'] -and $exception.StatusCode) {
            $HttpStatusCode = [int]$exception.StatusCode
        }
    }

    if (-not $HttpStatusCode) {
        if ($Message -match '(?i)\b(?:HTTP(?:\s+error)?\s+|status code(?: does not indicate success)?\s*:\s*)(?<Status>[1-5][0-9]{2})\b') {
            $HttpStatusCode = [int]$Matches.Status
        }
        elseif ($Message -eq 'Unauthorized') {
            $HttpStatusCode = 401
        }
        elseif ($Message -eq 'Forbidden') {
            $HttpStatusCode = 403
        }
    }

    if ($HttpStatusCode -ge 100 -and $HttpStatusCode -le 599) {
        $statusName = [System.Net.HttpStatusCode][int]$HttpStatusCode
        return "HTTP $HttpStatusCode ($statusName)."
    }
    if ($exception -is [System.TimeoutException] -or $exception -is [System.OperationCanceledException]) {
        return 'The operation timed out or was canceled.'
    }
    if ($exception -is [System.UriFormatException]) {
        return 'The request URL was invalid.'
    }

    return 'No HTTP status was available.'
}

function Get-PurviewSpoPolicyHeader {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string]$TenantId,

        [string]$RefererPath = '/settings/application-settings/recordsmanagement',

        [string]$ClientPage = 'settings_appview@scc-runtime',

        [string]$RequestContext = 'appId=cid-v1:24b64180-172a-4f78-a057-708a336e0df1',

        [string]$ClientPackageVersion,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession
    )

    return Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath $RefererPath -ClientPage $ClientPage -RequestContext $RequestContext -ClientPackageVersion $ClientPackageVersion -WebSession $WebSession
}

function Get-PurviewReleaseMetadataPath {
    param([string] $Name)

    $moduleRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $packagedPath = Join-Path $moduleRoot "metadata/$Name"
    if (Test-Path -LiteralPath $packagedPath -PathType Leaf) {
        return $packagedPath
    }

    $repositoryRoot = Split-Path -Parent $moduleRoot
    return Join-Path $repositoryRoot "build/metadata/$Name"
}

function Get-PurviewSurfaceRegistryPath {
    [CmdletBinding()]
    [OutputType([string])]
    param()

    return Get-PurviewReleaseMetadataPath -Name 'purview-surface-registry.json'
}

function Get-PurviewSpecCandidateArtifactPath {
    [CmdletBinding()]
    [OutputType([string])]
    param()

    return Get-PurviewReleaseMetadataPath -Name 'purview-spec-candidates.json'
}

function Get-PurviewSurfaceRegistryData {
    [CmdletBinding()]
    param()

    $registryPath = Get-PurviewSurfaceRegistryPath
    if (-not (Test-Path -LiteralPath $registryPath)) {
        throw "Purview surface registry was not found at '$registryPath'."
    }

    $registryItem = Get-Item -LiteralPath $registryPath
    $registryLastWriteTimeUtc = $registryItem.LastWriteTimeUtc
    $shouldReload = (-not $script:purviewSurfaceRegistryCache) `
        -or ($script:purviewSurfaceRegistryCachePath -ne $registryPath) `
        -or (-not $script:purviewSurfaceRegistryCacheLastWriteTimeUtc) `
        -or ($script:purviewSurfaceRegistryCacheLastWriteTimeUtc -ne $registryLastWriteTimeUtc)

    if ($shouldReload) {
        $script:purviewSurfaceRegistryCache = (Get-Content -LiteralPath $registryPath -Raw).TrimStart([char]0xFEFF) | ConvertFrom-Json -Depth 100
        $script:purviewSurfaceRegistryCachePath = $registryPath
        $script:purviewSurfaceRegistryCacheLastWriteTimeUtc = $registryLastWriteTimeUtc
    }

    return $script:purviewSurfaceRegistryCache
}

function Invoke-PurviewRegisteredRoute {
    [CmdletBinding()]
    [OutputType([object], [object[]])]
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [string]$TenantId,

        [hashtable]$Headers,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [object]$Body,

        [hashtable]$PlaceholderValues,

        [string]$ExpectedProxyGetUri,

        [switch]$AllowUnstable,

        [switch]$RawResponse,

        [switch]$PreserveJsonArray,

        [switch]$PreserveJsonDateStrings,

        [switch]$RequireHttp200,

        [switch]$ValidateJsonMemberNames,

        [string]$OpaqueJsonProperty,

        [guid]$AuditEventRequestId,

        [switch]$ContentExplorer
    )

    $disconnectEpoch = $script:purviewDisconnectEpoch
    $initialSession = $script:purviewPortalSession
    $initialRevision = $script:purviewConnectionRevision
    $route = Get-PurviewRegisteredRoute -Name $Name
    if (-not $AllowUnstable -and -not $route.stable) {
        throw "Purview route '$Name' is not marked stable in the surface registry."
    }

    $resolvedPath = [string]$route.path
    $resolvedPlaceholders = @{}
    if ($route.PSObject.Properties['defaultPlaceholderValues'] -and $route.defaultPlaceholderValues) {
        foreach ($property in $route.defaultPlaceholderValues.PSObject.Properties) {
            $resolvedPlaceholders[$property.Name] = [string]$property.Value
        }
    }
    $resolvedTenantId = $TenantId
    $independentSession = $WebSession -and -not [object]::ReferenceEquals($WebSession, $script:purviewPortalSession)
    if ($WebSession -and $route.surface -eq 'Service') {
        throw 'Purview Service routes do not accept -WebSession.'
    }
    # A tenant embedded in a registered path must agree with the request headers.
    if ($PlaceholderValues -and $resolvedPath -match '\{(?:Encoded)?TenantId\}') {
        foreach ($key in @('TenantId', 'EncodedTenantId')) {
            if (-not $PlaceholderValues.ContainsKey($key)) { continue }
            $value = [string]$PlaceholderValues[$key]
            if ($key -eq 'EncodedTenantId') { $value = [uri]::UnescapeDataString($value) }
            if ([string]::IsNullOrWhiteSpace($value) -or
                (-not [string]::IsNullOrWhiteSpace($resolvedTenantId) -and $resolvedTenantId -ne $value)) {
                throw "Purview route '$Name' has a conflicting tenant placeholder."
            }
            $resolvedTenantId = $value
        }
    }
    if (-not $independentSession -and [string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        $connection = Get-PurviewConnection
        if ($connection -and $connection.PSObject.Properties['TenantId'] -and -not [string]::IsNullOrWhiteSpace([string]$connection.TenantId)) {
            $resolvedTenantId = [string]$connection.TenantId
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        $encodedTenantId = [uri]::EscapeDataString($resolvedTenantId)
        $resolvedPlaceholders['TenantId'] = $resolvedTenantId
        $resolvedPlaceholders['tenantId'] = $resolvedTenantId
        $resolvedPlaceholders['EncodedTenantId'] = $encodedTenantId
        $resolvedPlaceholders['encodedTenantId'] = $encodedTenantId
    }

    if ($PlaceholderValues) {
        foreach ($entry in @($PlaceholderValues.GetEnumerator())) {
            $resolvedPlaceholders[[string]$entry.Key] = [string]$entry.Value
        }
    }

    foreach ($placeholderName in @($resolvedPlaceholders.Keys)) {
        $resolvedPath = $resolvedPath.Replace("{$placeholderName}", [string]$resolvedPlaceholders[$placeholderName])
    }

    if ($resolvedPath -match '\{(?:Encoded)?TenantId\}') {
        throw "Purview route '$Name' requires a tenant ID."
    }

    $invokeParams = @{
        Path        = $resolvedPath
        Method      = [string]$route.method
        Headers     = $Headers
        RawResponse = $RawResponse
    }

    if ($PSBoundParameters.ContainsKey('WebSession')) {
        $invokeParams.WebSession = $WebSession
    }

    if (-not [string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        $invokeParams.TenantId = $resolvedTenantId
    }

    if ($PSBoundParameters.ContainsKey('Body')) {
        $invokeParams.Body = $Body
    }
    elseif ($route.PSObject.Properties.Name -contains 'body') {
        $invokeParams.Body = $route.body
    }

    if ($route.PSObject.Properties.Name -contains 'contentType') {
        $invokeParams.ContentType = [string]$route.contentType
    }

    if ($route.PSObject.Properties.Name -contains 'resource') {
       $invokeParams.Resource = [string]$route.resource
    }

    if ($route.PSObject.Properties.Name -contains 'serviceType') {
       $invokeParams.ServiceType = [string]$route.serviceType
    }

    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch
    if ($ContentExplorer -and ($route.surface -ne 'Proxy' -or $invokeParams.Method -ne 'GET' -or
        $invokeParams.ContainsKey('Body') -or $PSBoundParameters.ContainsKey('ExpectedProxyGetUri') -or
        $PSBoundParameters.ContainsKey('AuditEventRequestId') -or $PSBoundParameters.ContainsKey('OpaqueJsonProperty'))) {
        throw 'Content Explorer requires a bodyless proxy GET without proxy-only options.'
    }
    if ($PSBoundParameters.ContainsKey('ExpectedProxyGetUri')) {
        # Validate the selected surface before forwarding headers to any transport.
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $initialRevision
        if ($route.surface -ne 'Proxy' -or $invokeParams.Method -ne 'GET' -or $invokeParams.ContainsKey('Body') -or
            ![object]::ReferenceEquals($initialSession, $script:purviewPortalSession) -or
            ![string]::Equals("https://purview.microsoft.com/apiproxy$resolvedPath", $ExpectedProxyGetUri, [StringComparison]::Ordinal)) {
            throw 'Unexpected registered proxy read destination or connection.'
        }
        $invokeParams.ExpectedProxyGetUri = $ExpectedProxyGetUri
    }
    switch ([string]$route.surface) {
       'Portal' {
           return Invoke-PurviewPortalRequest @invokeParams
       }
       'Proxy' {
           foreach ($option in 'RequireHttp200', 'ValidateJsonMemberNames', 'PreserveJsonDateStrings', 'PreserveJsonArray') {
               if ($PSBoundParameters[$option]) {
                   $invokeParams[$option] = $true
               }
           }
           if ($ContentExplorer) {
               # The page carries its tenant in the resolved query and x-tid header.
               $invokeParams.Remove('TenantId')
               $invokeParams.Path = "/apiproxy$resolvedPath"
               $result = Invoke-PurviewPageRequest -ContentExplorer @invokeParams
           }
           else {
               foreach ($option in 'OpaqueJsonProperty', 'AuditEventRequestId') {
                   if ($PSBoundParameters.ContainsKey($option)) {
                       $invokeParams[$option] = $PSBoundParameters[$option]
                   }
               }
               if ($route.PSObject.Properties['tenantQueryParameterName']) {
                   $invokeParams.TenantQueryParameterName = [string]$route.tenantQueryParameterName
               }

               switch ($Name) {
                   'GetPurviewClassificationType' {
                       $invokeParams.PreserveJsonArray = $true
                       $invokeParams.PreserveJsonDateStrings = $true
                       $invokeParams.JsonAsHashtable = $true
                   }
                   { $_ -in 'GetDlpSetting', 'GetCopilotDataShareSettings' } {
                       # Settings can contain opaque date strings.
                       $invokeParams.PreserveJsonDateStrings = $true
                   }
                   { $_ -in 'GetAuditEnabled', 'GetPurviewDeviceOnboardingPackage', 'GetPurviewDeviceOffboardingPackage' } {
                       # Preserve singleton arrays so callers can reject invalid response shapes.
                       $invokeParams.PreserveJsonArray = $true
                   }
               }
               $result = Invoke-PurviewProxyRequest @invokeParams
           }

           if (($PreserveJsonArray -or $invokeParams['PreserveJsonArray']) -and $result -is [array]) {
               return ,$result
           }
           return $result
       }
       'Service' {
           $serviceInvokeParams = @{}
           foreach ($key in @('Path', 'Method', 'Headers', 'TenantId', 'Body', 'ContentType', 'Resource', 'ServiceType', 'RawResponse')) {
               if ($invokeParams.ContainsKey($key)) {
                   $serviceInvokeParams[$key] = $invokeParams[$key]
               }
           }

           if ($Name -eq 'GetPurviewCatalogOverview') {
               return ,(Invoke-PurviewServiceRequest @serviceInvokeParams -PreserveJsonArray)
           }
           return Invoke-PurviewServiceRequest @serviceInvokeParams
       }
       default {
           throw "Purview route '$Name' uses unsupported surface '$($route.surface)'."
       }
    }
}

function Remove-PurviewRequestErrorRecord {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Discarding a sensitive diagnostic is mandatory and requires no confirmation.')]
    param([System.Management.Automation.ErrorRecord]$Record)

    # The engine can put another ErrorRecord wrapping the same exception in history.
    for ($index = $global:Error.Count - 1; $index -ge 0; $index--) {
        if ([object]::ReferenceEquals($global:Error[$index], $Record) -or
            [object]::ReferenceEquals($global:Error[$index].Exception, $Record.Exception)) {
            $global:Error.RemoveAt($index)
        }
    }
}

function Resolve-PurviewGraphNextLink {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [object]$NextLink,

        [Parameter(Mandatory)]
        [ValidateSet('directory/administrativeUnits', 'sites', 'subscribedSkus', 'directoryRoles',
            'admin/serviceAnnouncement/messages', 'identity/conditionalAccess/policies')]
        [string]$Collection,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.HashSet[string]]$SeenLinks,

        [string]$FirstPageQuery
    )

    # Rebuild the registered route. Only the opaque query comes from the response.
    $version = if ($Collection -eq 'identity/conditionalAccess/policies') { 'beta' } else { 'v1.0' }
    $path = "/$version/$Collection"
    $prefix = '^(?:https://graph\.microsoft\.com(?::443)?|(?:https://purview\.microsoft\.com(?::443)?)?/apiproxy/msgraph)'
    if ($NextLink -isnot [string] -or $NextLink -match '[\\#\s\p{Cc}]' -or
        $NextLink -notmatch ($prefix + [regex]::Escape($path) + '(\?.+)\z')) {
        throw [System.Management.Automation.ErrorRecord]::new(
            [System.IO.InvalidDataException]::new('Invalid Purview Graph continuation destination.'),
            'PurviewGraphContinuationResponseInvalid', 'InvalidData', $null)
    }

    $uri = "https://purview.microsoft.com/apiproxy/msgraph$path$($Matches[1])"
    # Include the registered first page in the 1,000-page limit.
    if ($Matches[1] -ceq $FirstPageQuery -or $SeenLinks.Count -ge 999 -or -not $SeenLinks.Add($uri)) {
        throw [System.Management.Automation.ErrorRecord]::new(
            [System.IO.InvalidDataException]::new('Purview Graph continuation repeated a link or exceeded the page limit.'),
            'PurviewGraphContinuationResponseInvalid', 'InvalidData', $null)
    }

    return $uri
}

function Resolve-PurviewGraphCollection {
    param(
        $Response,
        [string]$Collection,
        [hashtable]$Headers,
        [string]$TenantId,
        [string]$FirstPageQuery,
        [int]$MaxPages = 1000
    )

    $seenLinks = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $records = [System.Collections.Generic.List[object]]::new()
    for ($page = 1; $page -le $MaxPages; $page++) {
        Assert-PurviewCollectionEnvelope -Response $Response -Field 'value'
        if ($Collection -in 'directory/administrativeUnits', 'sites') {
            if (Test-PurviewComplianceAdminError -Response $Response) {
                throw [System.Management.Automation.ErrorRecord]::new(
                    [System.IO.InvalidDataException]::new('Purview Graph reported a failed inventory page.'),
                    'PurviewCollectionResponseInvalid', 'InvalidData', $null)
            }
            foreach ($row in $Response.value) {
                # Administrative unit summaries can identify a row by display name alone.
                $key = $row.id
                if ($Collection -eq 'directory/administrativeUnits' -and $null -eq $key) {
                    $key = $row.displayName
                }
                if ($key -isnot [string] -or [string]::IsNullOrWhiteSpace($key)) {
                    throw [System.Management.Automation.ErrorRecord]::new(
                        [System.IO.InvalidDataException]::new('Purview Graph returned an invalid inventory record.'),
                        'PurviewCollectionResponseInvalid', 'InvalidData', $null)
                }
            }
        }
        $records.AddRange($Response.value)

        $nextLink = $Response.'@odata.nextLink'
        if ($null -eq $nextLink -or ($nextLink -is [string] -and [string]::IsNullOrWhiteSpace($nextLink))) {
            break
        }

        # Validate even the final page's link, but never fetch beyond the caller's budget.
        $uri = Resolve-PurviewGraphNextLink -NextLink $nextLink -Collection $Collection -SeenLinks $seenLinks -FirstPageQuery $FirstPageQuery
        if ($page -eq $MaxPages) { break }
        $Response = Invoke-PurviewProxyRequest -Uri $uri -GraphContinuation -Method Get -Headers $Headers -TenantId $TenantId -PreserveJsonArray
    }

    # Avoid emitting partial results if a later page is malformed or repeats.
    return $records
}

function Set-PurviewWebRequestBody {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Only updates the in-memory web cmdlet parameters.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable]$Request,

        [Parameter(Mandatory)]
        [System.Collections.Generic.IDictionary[string, object]]$Options
    )

    if (-not $Options.ContainsKey('Body')) {
        return
    }

    $body = $Options['Body']
    if ($body -is [System.IO.FileInfo]) {
        # Invoke-WebRequest resolves InFile as a PowerShell path.
        $Request.InFile = [System.Management.Automation.WildcardPattern]::Escape($body.FullName)
    }
    else {
        $Request.Body = $body
    }

    $isRawContent = (
        $body -is [byte[]] -or $body -is [System.IO.Stream] -or
        $body -is [System.IO.FileInfo] -or $body -is [System.Net.Http.HttpContent] -or
        $body -is [System.Xml.XmlNode]
    )

    $sessionHeaders = if ($Request['WebSession']) { (Get-PurviewSessionDefault -WebSession $Request.WebSession).Headers }
    $contentType = $null
    if ($Options.ContainsKey('ContentType')) {
        $contentType = $Options['ContentType']
        $Request.ContentType = $contentType
    }
    elseif ($Request.Headers.ContainsKey('Content-Type')) {
        $contentType = $Request.Headers['Content-Type']
    }
    elseif ($sessionHeaders -and $sessionHeaders.ContainsKey('Content-Type')) {
        $contentType = $sessionHeaders['Content-Type']
    }
    elseif (-not $isRawContent) {
        $contentType = 'application/json'
        $Request.ContentType = $contentType
    }

    if ($contentType -match '^\s*(?:application/json|[^/;\s]+/[^/;\s]+\+json)\s*(?:;|$)' -and
        -not $isRawContent -and $body -isnot [string]) {
        # Binding InputObject directly preserves empty and single-item arrays.
        $Request.Body = ConvertTo-PurviewRequestJson -InputObject $body -Depth 20 -Description 'Purview request body'
    }
}

function Test-PurviewConnectionRefreshRequired {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [switch]$RequireXsrfCookie
    )

    $resolvedSession = if ($WebSession) { $WebSession } else { $script:purviewPortalSession }
    if (-not $resolvedSession) {
        return $true
    }

    $portalCookie = Find-PurviewSessionCookie -WebSession $resolvedSession -Name 'sccauth' -EnsurePurviewHost
    if (-not $portalCookie -or [string]::IsNullOrWhiteSpace([string]$portalCookie.Value)) {
        return $true
    }

    if ($RequireXsrfCookie -and -not (Find-PurviewSessionCookie -WebSession $resolvedSession -Name 'XSRF-TOKEN' -EnsurePurviewHost)) {
        return $true
    }

    if (-not $script:purviewPortalConnection) {
        return $true
    }

    foreach ($propertyName in @('ClientVersion', 'ClientPackageVersion')) {
        if (-not $script:purviewPortalConnection.PSObject.Properties[$propertyName]) {
            return $true
        }

        if ([string]::IsNullOrWhiteSpace([string]$script:purviewPortalConnection.$propertyName)) {
            return $true
        }
    }

    if ($script:purviewPortalConnection.PSObject.Properties['TenantId'] -and
        -not [string]::IsNullOrWhiteSpace([string]$script:purviewPortalConnection.TenantId)) {
        return $false
    }

    $retry = $script:purviewTenantDiscoveryRetry
    if ($retry -and
        [object]::ReferenceEquals($resolvedSession, $script:purviewPortalSession) -and
        [object]::ReferenceEquals($retry.ConnectionRevision, $script:purviewConnectionRevision) -and
        [string]::Equals($retry.CookieFingerprint, (Get-PurviewTenantDiscoveryCookieFingerprint -WebSession $resolvedSession), [StringComparison]::Ordinal)) {
        $elapsed = (Get-Date -AsUTC) - $retry.AttemptedAtUtc
        return ($elapsed.TotalSeconds -lt 0 -or $elapsed.TotalMinutes -ge 5)
    }

    return $true
}

function Test-PurviewUnexpectedHtmlResponse {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowEmptyString()]
        [string]$Content
    )

    if ([string]::IsNullOrWhiteSpace($Content)) {
        return $false
    }

    $trimmedContent = $Content.TrimStart()
    return (
        $trimmedContent.StartsWith('<!DOCTYPE html', [System.StringComparison]::OrdinalIgnoreCase) -or
        $trimmedContent.StartsWith('<html', [System.StringComparison]::OrdinalIgnoreCase) -or
        $trimmedContent -match '<title>.*(Microsoft Purview|Microsoft Entra|Sign in).*<\/title>'
    )
}

function Set-PurviewConnectionSettingsCore {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates only the in-memory session state for the current PowerShell session')]
    [CmdletBinding(DefaultParameterSetName = 'Manual')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Manual')]
        $SccAuth,

        [Parameter(ParameterSetName = 'Manual')]
        $Xsrf,

        [Parameter(Mandatory, ParameterSetName = 'WebSession')]
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [string]$TenantId,

        [string]$ClientVersion,

        [string]$UserAgent,

        [string]$AuthSource = 'PortalCookies',

        [string]$AuthFlow,

        [string]$BrowserPath,

        [string]$BrowserProfilePath,

        [switch]$SkipValidation,

        [Parameter(Mandatory, ParameterSetName = 'ResetWebSession')]
        [switch]$ResetWebSession,

        [hashtable]$ConnectionGuard,

        [switch]$VerifySsoTenant,

        [hashtable]$FailureContext
    )

    function Stop-PurviewCookieInput {
        param([string]$Message)

        if ($FailureContext) { $FailureContext.InputError = $Message }
        throw $Message
    }

    function ConvertTo-PlainTextValue {
        param(
            $Value
        )

        if ($Value -is [System.Security.SecureString]) {
            $pointer = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($Value)
            try {
                return [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)
            }
            finally {
                [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
            }
        }

        return [string]$Value
    }

    function Test-PurviewPortalCookieValue {
        param([string]$Value, [switch]$XsrfHeader)

        # CookieContainer errors can quote the input. Check cookie octets first.
        if ([string]::IsNullOrWhiteSpace($Value) -or $Value.Length -gt [Net.CookieContainer]::DefaultCookieLengthLimit -or
            $Value -cmatch '[^\x21\x23-\x2B\x2D-\x3A\x3C-\x5B\x5D-\x7E]') {
            return $false
        }
        return -not ($XsrfHeader -and [uri]::UnescapeDataString($Value) -match '[\x00-\x1f\x7f]')
    }

    function Copy-PurviewPortalAuthCookie {
        param([Microsoft.PowerShell.Commands.WebRequestSession]$Session)

        # Never canonicalize a fallback cookie into the source session.
        $jar = [Net.CookieContainer]::new()
        foreach ($name in 'sccauth', 'XSRF-TOKEN') {
            $cookie = Find-PurviewSessionCookie -WebSession $Session -Name $name
            if (-not $cookie -or $cookie.Domain -notin 'purview.microsoft.com', '.purview.microsoft.com' -or
                $cookie.Path -ne '/' -or $cookie.Port -or
                -not (Test-PurviewPortalCookieValue -Value $cookie.Value -XsrfHeader:($name -eq 'XSRF-TOKEN'))) {
                Stop-PurviewCookieInput "Reset requires a valid Purview root $name cookie. Reconnect with Connect-PurviewPortal."
            }
            $copy = [Net.Cookie]::new($name, $cookie.Value, '/')
            $copy.HttpOnly = $cookie.HttpOnly
            $copy.Secure = $cookie.Secure
            $copy.Expires = $cookie.Expires
            $jar.Add([uri]'https://purview.microsoft.com/', $copy)
        }
        # A more specific path can override the root sign-in on broker or proxy requests.
        if (-not (Get-PurviewTenantDiscoveryCookieFingerprint -WebSession $Session)) {
            Stop-PurviewCookieInput 'Reset requires an unambiguous Purview sign-in. Reconnect with Connect-PurviewPortal.'
        }
        return $jar
    }

    function Initialize-PurviewPortalCookieState {
        param(
            [Microsoft.PowerShell.Commands.WebRequestSession]$Session,

            [hashtable]$ConnectionGuard
        )

        if (-not $Session) {
            return
        }

        $xsrfCookie = Find-PurviewSessionCookie -WebSession $Session -Name 'XSRF-TOKEN' -EnsurePurviewHost
        if ($xsrfCookie -and -not [string]::IsNullOrWhiteSpace([string]$xsrfCookie.Value)) {
            return
        }

        Assert-PurviewConnectionNotDisconnected @ConnectionGuard
        try {
            Invoke-PurviewCookiePrimingRequest -WebSession $Session
        }
        catch {
            Assert-PurviewConnectionNotDisconnected @ConnectionGuard
            Write-Verbose 'Purview portal session priming did not complete.'
        }
    }

    if (-not $ConnectionGuard) {
        $ConnectionGuard = @{
            Epoch = $script:purviewDisconnectEpoch
            ConnectionRevision = $script:purviewConnectionRevision
        }
    }
    $explicitCookies = $ResetWebSession
    if ($PSCmdlet.ParameterSetName -eq 'ResetWebSession') {
        $ErrorActionPreference = 'Stop'
        if (-not $ResetWebSession) { Stop-PurviewCookieInput 'Specify -ResetWebSession to reset the portal session.' }
        $active = $script:purviewPortalSession
        $current = $script:purviewPortalConnection
        if (-not $active -or -not $current) {
            Stop-PurviewCookieInput 'Not connected to the Purview portal. Run Connect-PurviewPortal first.'
        }
        $TenantId = $current.TenantId
        $ClientVersion = $current.ClientVersion
        $UserAgent = (Get-PurviewSessionDefault -WebSession $active).UserAgent
        $AuthSource = 'WebSession'
        $AuthFlow = 'ResetWebSession'
    }
    $resolvedUserAgent = if (-not [string]::IsNullOrWhiteSpace($UserAgent)) { $UserAgent } else { Get-PurviewDefaultUserAgent }
    $resolvedClientVersion = if (-not [string]::IsNullOrWhiteSpace($ClientVersion)) { $ClientVersion } else { '1.0.2774.1' }
    $resolvedClientPackageVersion = '1.1.722.14'
    $resolvedSession = $null
    $reusePreparedSession = $false

    if ($ResetWebSession) {
        if ($current.ClientPackageVersion) { $resolvedClientPackageVersion = $current.ClientPackageVersion }
        $resolvedSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
        $resolvedSession.Cookies = Copy-PurviewPortalAuthCookie -Session $active
    }
    elseif ($PSCmdlet.ParameterSetName -eq 'WebSession') {
        $activeSession = $script:purviewPortalSession
        if ($null -ne $activeSession -and (
                [object]::ReferenceEquals($WebSession, $activeSession) -or
                ($null -ne $WebSession.Cookies -and [object]::ReferenceEquals($WebSession.Cookies, $activeSession.Cookies))
            )) {
            # Preserve local-only reconnect when both canonical portal cookies are already available.
            if ($SkipValidation -and $WebSession.Cookies) {
                $portalCookies = $WebSession.Cookies.GetCookies('https://purview.microsoft.com/')
                $candidatePortalCookie = $portalCookies['sccauth']
                $candidateXsrfCookie = $portalCookies['XSRF-TOKEN']
                $reusePreparedSession = (
                    $null -ne $candidatePortalCookie -and $null -ne $candidateXsrfCookie -and
                    $candidatePortalCookie.Domain -match '(^|\.)purview\.microsoft\.com$' -and $candidatePortalCookie.Path -eq '/' -and
                    $candidateXsrfCookie.Domain -match '(^|\.)purview\.microsoft\.com$' -and $candidateXsrfCookie.Path -eq '/' -and
                    -not [string]::IsNullOrWhiteSpace($candidatePortalCookie.Value) -and
                    -not [string]::IsNullOrWhiteSpace($candidateXsrfCookie.Value)
                )
            }

            if (-not $reusePreparedSession) {
                $ErrorActionPreference = 'Stop'
                throw [System.Management.Automation.ErrorRecord]::new(
                    [InvalidOperationException]::new('The supplied web session shares state with the active Purview connection and requires priming or validation. Supply a session with its own cookie container or disconnect before reconnecting with this session.'),
                    'PurviewReconnectSessionAliased', 'InvalidOperation', $null
                )
            }
        }

        $resolvedSession = $WebSession
    }
    else {
        $resolvedSccAuth = ConvertTo-PlainTextValue -Value $SccAuth
        if ([string]::IsNullOrWhiteSpace($resolvedSccAuth)) {
            throw 'The supplied sccauth value is empty.'
        }

        $resolvedSession = New-Object Microsoft.PowerShell.Commands.WebRequestSession
        $resolvedSession.Cookies.Add((New-Object System.Net.Cookie('sccauth', $resolvedSccAuth, '/', 'purview.microsoft.com')))

        if ($PSBoundParameters.ContainsKey('Xsrf') -and $null -ne $Xsrf) {
            $resolvedXsrf = ConvertTo-PlainTextValue -Value $Xsrf
            if ([string]::IsNullOrWhiteSpace($resolvedXsrf)) {
                throw 'The supplied XSRF value is empty.'
            }
            if (-not (Test-PurviewPortalCookieValue -Value $resolvedXsrf -XsrfHeader)) {
                throw 'The supplied XSRF value is invalid.'
            }
            $resolvedSession.Cookies.Add((New-Object System.Net.Cookie('XSRF-TOKEN', $resolvedXsrf, '/', 'purview.microsoft.com')))
            $explicitCookies = $true
        }
    }

    # PowerShell merges request headers into WebRequestSession.Headers. Detach first
    # because even an independent session can share the active header dictionary.
    $originalSessionHeaders = $resolvedSession.Headers
    $originalSessionUserAgent = $resolvedSession.UserAgent
    $defaults = Get-PurviewSessionDefault -WebSession $resolvedSession
    $candidateSessionHeaders = Copy-PurviewSessionHeader -Defaults $defaults -Overrides @{ tenantid = $null; 'x-tid' = $null }
    if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
        $candidateSessionHeaders['tenantid'] = $TenantId
        $candidateSessionHeaders['x-tid'] = $TenantId
    }

    $connectionCommitted = $false
    $validationStage = $null

    try {
        Assert-PurviewConnectionNotDisconnected @connectionGuard
        if (-not $reusePreparedSession) {
            $resolvedSession.Headers = $candidateSessionHeaders
            $resolvedSession.UserAgent = $resolvedUserAgent
            Initialize-PurviewPortalCookieState -Session $resolvedSession -ConnectionGuard $connectionGuard
            Assert-PurviewConnectionNotDisconnected @connectionGuard

            $portalCookie = Find-PurviewSessionCookie -WebSession $resolvedSession -Name 'sccauth' -EnsurePurviewHost
            if (-not $portalCookie -or [string]::IsNullOrWhiteSpace([string]$portalCookie.Value)) {
                throw 'The web session is missing the required purview.microsoft.com sccauth cookie.'
            }
        }

        $validationResults = [System.Collections.Generic.List[object]]::new()
        $resolvedTenantId = $TenantId
        $resolvedUsername = $null

        if (-not $SkipValidation) {
            $validationRequest = @{
                WebSession = $resolvedSession
                ConnectionGuard = $connectionGuard
                ValidationHeaders = @{
                    'client-version'    = $resolvedClientVersion
                    'x-clientpkgversion' = $resolvedClientPackageVersion
                }
                SkipConnectionRefresh = $true
                ConnectionTimeoutSeconds = 20
                OperationTimeoutSeconds = 20
                Debug = $false
                Verbose = $false
            }
            if ($TenantId) {
                $validationRequest.ValidationHeaders['tenantid'] = $TenantId
                $validationRequest.ValidationHeaders['x-tid'] = $TenantId
            }
            $validationStage = 'CachedRoles'
            $cachedRolesPath = '/api/v2/auth/GetCachedRoles?refreshCache=false'
            for ($attempt = 1; $attempt -le 3; $attempt++) {
                Assert-PurviewConnectionNotDisconnected @connectionGuard
                try {
                    $cachedRolesResponse = Invoke-PurviewPortalRequest -Path $cachedRolesPath -RawResponse -CallerHandlesHttpRetry @validationRequest
                    $status = $cachedRolesResponse.StatusCode
                    if (($null -ne $status -or $explicitCookies -or $VerifySsoTenant) -and [int]$status -notin 200..299) {
                        throw 'Unexpected validation status.'
                    }
                    break
                }
                catch {
                    Assert-PurviewConnectionNotDisconnected @connectionGuard
                    if ($attempt -eq 3 -or $_.Exception.Data['StatusCode'] -notin 502, 503, 504) {
                        throw
                    }
                    Start-Sleep -Seconds $attempt
                }
            }
            $validationResults.Add([pscustomobject]@{
                    Name       = 'GetCachedRoles'
                    Path       = $cachedRolesPath
                    StatusCode = [int]$cachedRolesResponse.StatusCode
                }) | Out-Null

            Assert-PurviewConnectionNotDisconnected @connectionGuard
            $validationStage = 'SpaAuthCode'
            $spaAuthCodeResponse = Invoke-PurviewPortalRequest -Path '/api/Auth/getSpaAuthCode' -RawResponse @validationRequest
            if (($explicitCookies -or $VerifySsoTenant) -and [int]$spaAuthCodeResponse.StatusCode -notin 200..299) { throw 'Unexpected validation status.' }
            $validationResults.Add([pscustomobject]@{
                    Name       = 'GetSpaAuthCode'
                    Path       = '/api/Auth/getSpaAuthCode'
                    StatusCode = [int]$spaAuthCodeResponse.StatusCode
                }) | Out-Null

            Assert-PurviewConnectionNotDisconnected @connectionGuard
            $validationStage = $null
            if ($VerifySsoTenant) {
                $validationStage = 'ResourceTenant'
                $validationRequest.RequireJsonObject = $true
                $candidateFingerprint = Get-PurviewIdentityCookieFingerprint -WebSession $resolvedSession
                if (-not $candidateFingerprint) { throw 'Missing candidate identity.' }
                Assert-PurviewConnectionNotDisconnected @connectionGuard
            }
            try {
                $tokenResponse = Invoke-PurviewPortalRequest -Path '/api/Auth/getToken?resource=https%3A%2F%2Fgraph.microsoft.com%2F' @validationRequest
                if ($VerifySsoTenant) {
                    Assert-PurviewConnectionNotDisconnected @connectionGuard
                    if ($candidateFingerprint -cne (Get-PurviewIdentityCookieFingerprint -WebSession $resolvedSession)) {
                        throw 'Candidate identity changed during token acquisition.'
                    }
                    $token = $tokenResponse.Token
                    if ($tokenResponse -is [array] -or $token -isnot [string] -or [string]::IsNullOrWhiteSpace($token)) {
                        throw 'Missing broker evidence.'
                    }
                    $graphToken = [Net.NetworkCredential]::new('', $token).SecurePassword
                    try {
                        $organizationId = Get-PurviewGraphIdentityId -Resource organization -GraphToken $graphToken -ConnectionGuard $connectionGuard
                    }
                    finally { $graphToken.Dispose() }
                    if (-not $organizationId -or ($TenantId -and $organizationId -ne [guid]$TenantId)) {
                        throw 'Resource tenant could not be confirmed.'
                    }
                    $resolvedTenantId = [string]$organizationId
                    # Graph proved the tenant. Decoding an opaque token for user metadata remains optional.
                    $validationStage = $null
                }
                if ($tokenResponse -and $tokenResponse.Token) {
                    $tokenMetadata = Get-PurviewJwtTokenDetail -AccessToken $tokenResponse.Token
                    if (-not $resolvedTenantId) {
                        $resolvedTenantId = $tokenMetadata.TenantId
                    }
                    if (-not $resolvedUsername) {
                        $resolvedUsername = $tokenMetadata.Username
                    }
                }

                $validationResults.Add([pscustomobject]@{
                        Name       = 'GetToken'
                        Path       = '/api/Auth/getToken?resource=https%3A%2F%2Fgraph.microsoft.com%2F'
                        StatusCode = 200
                    }) | Out-Null
            }
            catch {
                Assert-PurviewConnectionNotDisconnected @connectionGuard
                if ($validationStage) { throw }
                $validationResults.Add([pscustomobject]@{
                        Name       = 'GetToken'
                        Path       = '/api/Auth/getToken?resource=https%3A%2F%2Fgraph.microsoft.com%2F'
                        StatusCode = $null
                        Error      = 'The optional portal metadata probe did not complete.'
                    }) | Out-Null
            }
        }

        if ($ResetWebSession) {
            $validationStage = 'PortalCookies'
            # Validation can rotate or expire cookies and set unrelated ones.
            $resolvedSession.Cookies = Copy-PurviewPortalAuthCookie -Session $resolvedSession
            $validationStage = $null
        }
        $connection = [pscustomobject]@{
            PortalHost                 = 'purview.microsoft.com'
            TenantId                   = $resolvedTenantId
            Username                   = $resolvedUsername
            ClientVersion              = $resolvedClientVersion
            ClientPackageVersion       = $resolvedClientPackageVersion
            Source                     = $AuthSource
            AuthFlow                   = if (-not [string]::IsNullOrWhiteSpace($AuthFlow)) { $AuthFlow } else { $AuthSource }
            ConnectedAt                = Get-Date
            RefreshedAt                = Get-Date
            Validated                  = (-not $SkipValidation)
            SupportsProxyTenantInjection = (-not [string]::IsNullOrWhiteSpace($resolvedTenantId))
            BrowserPath                = $BrowserPath
            BrowserProfilePath         = $BrowserProfilePath
            HasRetainedBrowserProfile  = $false
            Validation                 = [object[]]$validationResults.ToArray()
        }
        $connection.PSObject.TypeNames.Insert(0, 'PurviewPortal.Connection')
        Assert-PurviewConnectionNotDisconnected @connectionGuard

        if ($reusePreparedSession) {
            $resolvedSession.Headers = $candidateSessionHeaders
            $resolvedSession.UserAgent = $resolvedUserAgent
        }
        $portalHeaders = @{ 'client-version' = $resolvedClientVersion }
        if ($resolvedTenantId) {
            $portalHeaders['tenantid'] = $resolvedTenantId
            $portalHeaders['x-tid'] = $resolvedTenantId
        }
        $nextRevision = [object]::new()
        $identity = $null
        if ($VerifySsoTenant -and -not $SkipValidation) {
            $identity = @{
                Connection = $connection
                Session = $resolvedSession
                Revision = $nextRevision
                RefreshedAt = $connection.RefreshedAt
                TenantId = $resolvedTenantId
                CookieFingerprint = $candidateFingerprint
                AccountVerification = 'Unknown'
                ResourceTenantVerification = 'Verified'
            }
        }
        # Registration can fail or change the candidate. Check identity after it
        # returns, then check ownership immediately before publishing.
        Register-PurviewActiveSessionHeader -Active $resolvedSession
        if ($identity) {
            $validationStage = 'ResourceTenant'
            if ($candidateFingerprint -cne (Get-PurviewIdentityCookieFingerprint -WebSession $resolvedSession)) {
                throw 'Candidate identity changed.'
            }
            $validationStage = $null
        }
        Assert-PurviewConnectionNotDisconnected @connectionGuard
        $script:purviewPortalSession = $resolvedSession
        $script:purviewPortalHeaders = $portalHeaders
        $script:purviewRetainedBrowserProfile = $null
        $script:purviewPortalConnection = $connection
        $script:purviewConnectionIdentity = $identity
        $script:purviewAccessTokenCache = @{}
        $script:purviewAccessTokenCacheFingerprint = $null
        if ($ResetWebSession) { $script:purviewTenantDiscoveryRetry = $null }
        $script:purviewConnectionRevision = $nextRevision
        $connectionCommitted = $true
        return $connection
    }
    catch {
        try {
            Assert-PurviewConnectionNotDisconnected @connectionGuard
        }
        catch {
            $ErrorActionPreference = 'Stop'
            throw $_
        }
        if ($validationStage) {
            if ($FailureContext) { $FailureContext.ValidationStage = $validationStage }
            throw [System.Management.Automation.ErrorRecord]::new(
                [InvalidOperationException]::new("Purview connection validation failed at $validationStage. Reconnect and try again."),
                'PurviewConnectionValidationFailed', 'ConnectionError', $null
            )
        }
        throw
    }
    finally {
        if (-not $connectionCommitted -and [object]::ReferenceEquals($resolvedSession.Headers, $candidateSessionHeaders)) {
            $resolvedSession.Headers = $originalSessionHeaders
            # PowerShell coerces a plain $null to an empty string on assignment.
            $resolvedSession.UserAgent = $originalSessionUserAgent ?? [NullString]::Value
        }
    }
}
