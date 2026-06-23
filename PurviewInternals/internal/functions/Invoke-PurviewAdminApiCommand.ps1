function Invoke-PurviewAdminApiCommand {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [string]$CmdletName,

        [Parameter(Mandatory)]
        [string]$RefererPath,

        [Parameter(Mandatory)]
        [string]$ClientPage,

        [string]$TenantId,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [hashtable]$Parameters,

        [hashtable]$AdditionalHeaders,

        [switch]$RawResponse
    )

    function Test-PurviewAdminCommandSupportsBrowserFallback {
        param(
            [string]$Name
        )

        return (
            $Name -like 'Set-*' -or
            $Name -like 'New-*' -or
            $Name -like 'Remove-*' -or
            $Name -like 'Start-*' -or
            $Name -like 'Disable-*'
        )
    }

    $resolvedSession = if ($WebSession) { $WebSession } else { $script:purviewPortalSession }
    if (-not $resolvedSession) {
        throw 'No Purview portal session is available. Run Connect-PurviewPortal first or provide -WebSession.'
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

    if ([string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        throw 'No Purview tenant ID is available. Run Connect-PurviewPortal first or provide -TenantId.'
    }

    $headers = Get-PurviewPortalRequestHeader -TenantId $resolvedTenantId -RefererPath $RefererPath -ClientPage $ClientPage -WebSession $resolvedSession
    if ($AdditionalHeaders) {
        foreach ($entry in @($AdditionalHeaders.GetEnumerator())) {
            $headers[$entry.Key] = $entry.Value
        }
    }

    $cmdletInput = @{
        CmdletName = $CmdletName
    }

    if ($PSBoundParameters.ContainsKey('Parameters')) {
        $cmdletInput.Parameters = $Parameters
    }

    $requestUri = 'https://purview.microsoft.com/apiproxy/admin/Beta/{0}/InvokeCommand' -f $resolvedTenantId
    $requestBody = @{
        CmdletInput = $cmdletInput
    } | ConvertTo-Json -Depth 25

    $invokeParams = @{
        Uri         = $requestUri
        Method      = 'Post'
        WebSession  = $resolvedSession
        Headers     = $headers
        Body        = $requestBody
        ContentType = 'application/json'
        ErrorAction = 'Stop'
    }

    $contentType = $null
    try {
        $response = Invoke-WebRequest @invokeParams
    }
    catch {
        $transportErrorMessage = $_.Exception.Message
        $connection = $script:purviewPortalConnection
        if (
            -not (Test-PurviewAdminCommandSupportsBrowserFallback -Name $CmdletName) -or
            -not $connection -or
            [string]::IsNullOrWhiteSpace([string]$connection.BrowserProfilePath)
        ) {
            throw "Purview admin InvokeCommand request failed for $CmdletName at $requestUri. $transportErrorMessage"
        }

        try {
            $browserResponse = Invoke-PurviewBrowserContextRequest -Uri $requestUri -Method 'Post' -StartUrl ('https://purview.microsoft.com{0}' -f $RefererPath) -Headers $headers -Body $requestBody -BrowserPath ([string]$connection.BrowserPath) -ProfilePath ([string]$connection.BrowserProfilePath) -UserAgent $resolvedSession.UserAgent
        }
        catch {
            throw "Purview admin InvokeCommand request failed for $CmdletName at $requestUri. $transportErrorMessage Browser fallback failed: $($_.Exception.Message)"
        }

        if ($browserResponse.StatusCode -ge 400) {
            throw "Purview admin InvokeCommand request failed for $CmdletName at $requestUri. Response status code does not indicate success: $($browserResponse.StatusCode)."
        }

        $response = [pscustomobject]@{
            StatusCode = $browserResponse.StatusCode
            Headers    = @{ 'Content-Type' = $browserResponse.ContentType }
            Content    = $browserResponse.Body
        }
    }

    if ($RawResponse) {
        return $response
    }

    if (Test-PurviewUnexpectedHtmlResponse -Content $response.Content) {
        throw "Purview admin InvokeCommand returned HTML instead of the expected payload for $CmdletName."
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
