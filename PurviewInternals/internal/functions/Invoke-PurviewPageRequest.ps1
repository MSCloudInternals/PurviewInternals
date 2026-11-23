function Invoke-PurviewPageRequest {
    [CmdletBinding(DefaultParameterSetName = 'Path')]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Path')]
        [string]$Path,

        [Parameter(Mandatory, ParameterSetName = 'Uri')]
        [string]$Uri,

        [ValidateSet('Get', 'Post', 'Put', 'Patch', 'Delete')]
        [string]$Method = 'Get',

        [hashtable]$Headers,

        $Body,

        [string]$ContentType,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [switch]$SkipConnectionRefresh,

        [switch]$RawResponse
    )

    $resolvedSession = if ($WebSession) { $WebSession } else { $script:purviewPortalSession }
    if (-not $resolvedSession) {
        $ErrorActionPreference = 'Stop'
        throw 'No Purview portal session is available. Run Connect-PurviewPortal first or provide -WebSession.'
    }

    if (-not $SkipConnectionRefresh -and -not $WebSession -and $resolvedSession -eq $script:purviewPortalSession -and (Test-PurviewConnectionRefreshRequired -WebSession $resolvedSession)) {
        $null = Update-PurviewConnectionSettings
    }

    $requestUri = if ($PSCmdlet.ParameterSetName -eq 'Uri') {
        $Uri
    }
    else {
        $trimmedPath = $Path.Trim()
        if ($trimmedPath -match '^https?://') {
            $trimmedPath
        }
        elseif ($trimmedPath.StartsWith('/')) {
            'https://purview.microsoft.com{0}' -f $trimmedPath
        }
        else {
            'https://purview.microsoft.com/{0}' -f $trimmedPath
        }
    }

    $invokeParams = @{
        Uri         = $requestUri
        Method      = $Method
        WebSession  = $resolvedSession
        Headers     = if ($Headers) { $Headers } else { @{} }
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
        throw "Purview page request failed for $Method $requestUri. $($_.Exception.Message)"
    }

    if ($RawResponse) {
        return $response
    }

    if (Test-PurviewUnexpectedHtmlResponse -Content $response.Content) {
        throw "Purview page request returned HTML instead of the expected payload for $Method $requestUri."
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
