$script:purviewRequestFrames = [Collections.Generic.List[object]]::new()
$script:purviewSessionPrivateHeaders = @(
    'tenantid', 'x-tid', 'Authorization', 'Proxy-Authorization', 'Cookie', 'x-xsrf-token', 'x-ms-continuationtoken'
)

# Weak keys let unused dictionaries disappear. A surviving alias must neither
# keep its owner alive nor acquire its credentials when the owner is collected.
$script:purviewHeaderOwners = [Runtime.CompilerServices.ConditionalWeakTable[
    Collections.Generic.Dictionary[string,string],
    WeakReference[Microsoft.PowerShell.Commands.WebRequestSession]
]]::new()

function Register-PurviewActiveSessionHeader {
    param([Microsoft.PowerShell.Commands.WebRequestSession]$Active = $script:purviewPortalSession)
    if ($null -eq $active -or $null -eq $active.Headers) { return }

    $owner = $null
    if ($script:purviewHeaderOwners.TryGetValue($active.Headers, [ref]$owner)) { return }

    # Only persistent defaults have an owner. Temporary dictionaries are
    # resolved by their live frame and scrubbed on unwind.
    foreach ($frame in $script:purviewRequestFrames) {
        if ([object]::ReferenceEquals($frame.RequestHeaders, $active.Headers)) { return }
    }
    $owner = [WeakReference[Microsoft.PowerShell.Commands.WebRequestSession]]::new($active)
    $null = $script:purviewHeaderOwners.TryAdd($active.Headers, $owner)
}

function Get-PurviewSessionDefault {
    param([Microsoft.PowerShell.Commands.WebRequestSession]$WebSession)

    Register-PurviewActiveSessionHeader
    foreach ($frame in $script:purviewRequestFrames) {
        if ([object]::ReferenceEquals($frame.RequestHeaders, $WebSession.Headers)) {
            if ([object]::ReferenceEquals($frame.Session, $WebSession)) {
                return $frame.Defaults
            }
            # Only the dictionary is shared. Keep the borrowing session's own agent.
            return @{ Headers = $frame.Defaults.Headers; UserAgent = $WebSession.UserAgent; Shared = $true }
        }
    }

    $reference = $null
    $owner = $null
    $shared = $null -ne $WebSession.Headers -and
        $script:purviewHeaderOwners.TryGetValue($WebSession.Headers, [ref]$reference) -and
        (-not $reference.TryGetTarget([ref]$owner) -or -not [object]::ReferenceEquals($owner, $WebSession))
    return @{ Headers = $WebSession.Headers; UserAgent = $WebSession.UserAgent; Shared = $shared }
}

function Copy-PurviewSessionHeader {
    param(
        [hashtable]$Defaults,
        [hashtable]$Overrides,
        [string[]]$ExcludeDefaultHeaders
    )

    $source = $Defaults.Headers
    $comparer = $source.psbase.Comparer ?? [StringComparer]::OrdinalIgnoreCase
    $copy = [Collections.Generic.Dictionary[string,string]]::new($comparer)
    foreach ($key in $source.psbase.Keys) {
        # HTTP overrides are case-insensitive even with an ordinal dictionary.
        if ($Overrides -and $key -in $Overrides.psbase.Keys) { continue }
        if ($key -in $ExcludeDefaultHeaders) { continue }
        if ($Defaults.Shared -and $key -in $script:purviewSessionPrivateHeaders) { continue }
        $copy[$key] = $source[$key]
    }
    return $copy
}

function Copy-PurviewSessionForSingleAttempt {
    param([Microsoft.PowerShell.Commands.WebRequestSession]$WebSession)

    # Resolve aliases on the original session before cloning loses that identity.
    $defaults = Get-PurviewSessionDefault -WebSession $WebSession
    $copy = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
    $copy.Headers = Copy-PurviewSessionHeader -Defaults $defaults
    $copy.UserAgent = $defaults.UserAgent ?? [NullString]::Value
    $copy.Cookies = $WebSession.Cookies
    $copy.Proxy = $WebSession.Proxy
    $copy.Credentials = $WebSession.Credentials
    $copy.UseDefaultCredentials = $WebSession.UseDefaultCredentials
    $copy.Certificates = $WebSession.Certificates
    $copy.MaximumRetryCount = 0
    $copy.MaximumRedirection = 0
    return $copy
}

function Invoke-PurviewSessionWebRequest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable]$Request,

        [string[]]$ExcludeDefaultHeaders
    )

    # Invoke-WebRequest mutates Headers and UserAgent before transport, even
    # on failure. Nested calls inherit defaults but unwind to their caller.
    $session = $Request.WebSession
    $priorMaximumRedirection = $session.MaximumRedirection
    $priorMaximumRetryCount = $session.MaximumRetryCount
    $defaults = Get-PurviewSessionDefault -WebSession $session
    $frame = @{
        Session = $session
        Defaults = $defaults
        PriorHeaders = $session.Headers
        PriorAgent = $session.UserAgent
        RequestHeaders = Copy-PurviewSessionHeader -Defaults $defaults -Overrides $Request.Headers -ExcludeDefaultHeaders $ExcludeDefaultHeaders
    }
    $script:purviewRequestFrames.Add($frame)
    try {
        $session.Headers = $frame.RequestHeaders
        $session.UserAgent = $defaults.UserAgent ?? [NullString]::Value
        if ($Request.ContainsKey('MaximumRetryCount') -and $Request.MaximumRetryCount -eq 0) {
            # A bound zero does not reset the web session's retry count.
            $session.MaximumRetryCount = 0
        }
        Invoke-WebRequest @Request
    }
    finally {
        $null = $script:purviewRequestFrames.Remove($frame)
        if ($Request.ContainsKey('MaximumRedirection')) {
            $session.MaximumRedirection = $priorMaximumRedirection
        }
        if ($Request.ContainsKey('MaximumRetryCount')) {
            $session.MaximumRetryCount = $priorMaximumRetryCount
        }
        if ([object]::ReferenceEquals($session, $frame.Session) -and
            [object]::ReferenceEquals($session.Headers, $frame.RequestHeaders)) {
            $session.Headers = $frame.PriorHeaders
            $session.UserAgent = $frame.PriorAgent ?? [NullString]::Value
        }

        # Another session may still reference this dictionary after the frame
        # expires. Retire it in place, even if a reconnect replaced the owner.
        $retired = $frame.RequestHeaders
        $retired.Clear()
        foreach ($key in $frame.Defaults.Headers.psbase.Keys) {
            if ($key -in $script:purviewSessionPrivateHeaders) {
                continue
            }
            $retired[$key] = $frame.Defaults.Headers[$key]
        }
    }
}

function Invoke-PurviewCookiePrimingRequest {
    param(
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,
        [switch]$Bootstrap
    )

    $request = @{
        Uri = 'https://purview.microsoft.com/'
        Method = 'Get'
        WebSession = $WebSession
        ConnectionTimeoutSeconds = 20
        OperationTimeoutSeconds = 20
        Headers = @{ Referer = 'https://purview.microsoft.com/' }
        Debug = $false
        Verbose = $false
        ErrorAction = 'Stop'
    }
    if ($Bootstrap) { $request.MaximumRedirection = 20 }
    $null = Invoke-PurviewIsolatedAuthRequest -Request $request -SessionTransport
}
