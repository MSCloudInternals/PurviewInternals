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

    $disconnectEpoch = $script:purviewDisconnectEpoch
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

    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch
    try {
        $response = Invoke-WebRequest @invokeParams
    }
    catch {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -AfterDispatch
        throw "Purview page request failed for $Method $requestUri. $($_.Exception.Message)"
    }

    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -AfterDispatch
    if ($RawResponse) {
        return $response
    }

    $content = $response.Content
    $contentType = [string]$response.Headers['Content-Type']
    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -AfterDispatch
    if (Test-PurviewUnexpectedHtmlResponse -Content $content) {
        throw "Purview page request returned HTML instead of the expected payload for $Method $requestUri."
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
