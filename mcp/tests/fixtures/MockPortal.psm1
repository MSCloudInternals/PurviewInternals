$moduleRoot = Join-Path $PSScriptRoot '..\..\..\PurviewInternals'
foreach ($name in @(
    'Find-PurviewSessionCookie', 'Get-PurviewDefaultUserAgent', 'Get-PurviewSurfaceRegistry',
    'Get-PurviewRegisteredRoute', 'Get-PurviewPortalContextHeaders', 'Get-PurviewPortalRequestHeader',
    'Get-PurviewAuditPageHeader', 'Get-PurviewInformationBarrierPageHeader',
    'Invoke-PurviewRegisteredRoute', 'Invoke-PurviewProxyRequest', 'Test-PurviewConnectionRefreshRequired',
    'Test-PurviewUnexpectedHtmlResponse'
)) {
    . (Join-Path $moduleRoot "internal\functions\$name.ps1")
}
foreach ($name in @('Connect-PurviewPortal', 'Set-PurviewConnectionSettings', 'Get-PurviewConnection')) {
    . (Join-Path $moduleRoot "functions\$name.ps1")
}

function Invoke-WebRequest {
    [CmdletBinding()]
    param(
        [string]$Uri,
        [string]$Method,
        $WebSession,
        $Headers,
        $Body,
        [string]$ContentType
    )

    $request = @{ uri = $Uri; method = $Method; body = $Body }
    Add-Content -LiteralPath $env:PURVIEW_MCP_TEST_REQUESTS -Value ($request | ConvertTo-Json -Compress)
    if ($Method -ine 'Get' -or $Body) { throw 'Fixture blocked a non-read request.' }
    if ($Uri -eq 'https://purview.microsoft.com/') {
        $WebSession.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'fixture-xsrf', '/', 'purview.microsoft.com'))
        return [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{}' }
    }
    $fixture = Get-Content -LiteralPath $env:PURVIEW_MCP_TEST_RESPONSE -Raw | ConvertFrom-Json -AsHashtable
    if ($fixture.ContainsKey('delay')) { Start-Sleep -Milliseconds $fixture.delay }
    if ($fixture.ContainsKey('error')) { throw $fixture.error }
    return [pscustomobject]@{
        StatusCode = if ($fixture.ContainsKey('status')) { $fixture.status } else { 200 }
        Headers = @{ 'Content-Type' = 'application/json' }
        Content = $fixture.content
    }
}

if ($env:PURVIEW_MCP_TEST_BAD_ROUTE) {
    function Get-PurviewRegisteredRoute {
        param([string]$Name)
        $route = [pscustomobject]@{ name = $Name; stable = $true; method = 'GET'; surface = 'Proxy'; path = '/di/find/ComplianceTag' }
        switch ($env:PURVIEW_MCP_TEST_BAD_ROUTE) {
            'method' { $route.method = 'POST' }
            'path' { $route.path = '/di/find/Other' }
            'surface' { $route.surface = 'Service' }
            'stable' { $route.stable = $false }
            'body' { $route | Add-Member -NotePropertyName body -NotePropertyValue @{ CmdletName = 'Set-PolicyConfig' } }
        }
        return $route
    }
}
