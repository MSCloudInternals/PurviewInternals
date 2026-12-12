# Run in a fresh pwsh process against one local stage. All external I/O is synthetic.
param([Parameter(Mandatory)][string]$Manifest)
$ErrorActionPreference = 'Stop'
$m = Import-Module $Manifest -Force -PassThru
$dir = [IO.Directory]::CreateTempSubdirectory('purview-trace-')
try {
    & $m {
        param($Root)
        $script:trace = [Collections.Generic.List[string]]::new()
        $script:clock = 0L
        $script:route = '11111111-2222-3333-4444-555555555555'
        $script:principal = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
        $script:fixtureRoot = $Root
        function Resolve-PurviewBrowserPath { Join-Path $script:fixtureRoot 'browser' }
        function Get-PurviewBrowserMonotonicMilliseconds { $script:clock }
        function Start-Sleep { param($Milliseconds) $script:clock += $Milliseconds }
        function Get-PurviewUnusedTcpPort { 9222 }
        function Start-PurviewBrowserProcess {
            param($BrowserPath,$ArgumentList)
            $script:trace.Add(($ArgumentList -join ' ').Replace($script:fixtureRoot,'<fixture>'))
            [pscustomobject]@{ Id = 42 }
        }
        function Stop-PurviewBrowserProcess { $script:trace.Add('closed') }
        function Get-PurviewBrowserCdpVersion {
            param($Port,$DeadlineMilliseconds)
            $script:trace.Add("deadline $DeadlineMilliseconds")
            @{ webSocketDebuggerUrl = 'ws://fixture' }
        }
        function Get-PurviewBrowserPreferredTargetContext {
            @{ Type='page'; Url='https://purview.microsoft.com/'; WebSocketUrl='ws://fixture/page' }
        }
        function Get-PurviewBrowserCookieJar {
            foreach ($key in 'sccauth','XSRF-TOKEN') {
                @{ name=$key; value='synthetic'; domain='purview.microsoft.com'; path='/' }
            }
        }
        function Get-PurviewJwtTokenDetail { @{ Username='fixture' } }
        function Invoke-WebRequest {
            [CmdletBinding()]
            param($Uri,$Method,$WebSession,$Headers,$Body,$ContentType,$ConnectionTimeoutSeconds,$OperationTimeoutSeconds,[switch]$SkipHttpErrorCheck)
            $active = [object]::ReferenceEquals($WebSession,$script:purviewPortalSession)
            $script:trace.Add("$Method $Uri active=$active routed=$($Headers.tenantid -eq $script:route) paired=$($Headers.'x-tid' -eq $script:route)")
            $content = if ($Uri -like '*/getToken*') { '{"Token":"fixture"}' }
                elseif ($Uri -like '*ApplicationUserContext*') { @{ userInfo=@{id=$script:principal} } | ConvertTo-Json }
                else { '{}' }
            [pscustomobject]@{ StatusCode=200; Headers=@{'Content-Type'='application/json'}; Content=$content }
        }
        function Invoke-RestMethod {
            [CmdletBinding()]
            param($Uri,$Authentication,$Token,$MaximumRedirection,$TimeoutSec)
            $script:trace.Add("Graph $Uri $Authentication redirects=$MaximumRedirection")
            if ($Uri -like '*/me?*') { return @{id=$script:principal} }
            @{value=@(@{id=$script:route})}
        }
        foreach ($leg in 'Visible','Reset') {
            $old = $script:purviewPortalSession
            $c = if ($leg -eq 'Visible') {
                Connect-PurviewPortal -SSO -Visible -TenantId $script:route -ProfilePath $Root -BrowserPath (Join-Path $Root 'browser')
            } else { Connect-PurviewPortal -ResetWebSession }
            $initial = Get-PurviewConnection -Status
            $verified = Get-PurviewConnection -VerifyIdentity
            if (!$c.Validated -or $c.Username -ne 'fixture' -or $c.TenantId -ne $script:route -or
                [object]::ReferenceEquals($old,$script:purviewPortalSession) -or
                $verified.AccountVerification -ne 'Verified' -or $verified.ResourceTenantVerification -ne 'Verified' -or
                $initial.HasRetainedBrowserProfile -ne ($leg -eq 'Visible')) { throw "Unexpected $leg result" }
            $script:trace.Add("$leg $($c.AuthFlow) $($c.Source) initial=$($initial.ResourceTenantVerification) verified=$($verified.AccountVerification)/$($verified.ResourceTenantVerification) retained=$($initial.HasRetainedBrowserProfile)")
        }
        $null = Disconnect-PurviewPortal
        $script:trace
    } $dir.FullName
} finally { $dir.Delete($true) }
