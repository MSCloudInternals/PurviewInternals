$script:purviewRequestFrames = [Collections.Generic.List[object]]::new()

function Get-PurviewSessionDefault {
    param([Microsoft.PowerShell.Commands.WebRequestSession]$WebSession)

    # Sessions can share a live request dictionary. Only its owner also
    # borrowed the user agent. An unrecognized dictionary is authoritative.
    foreach ($frame in $script:purviewRequestFrames) {
        if ([object]::ReferenceEquals($frame.RequestHeaders, $WebSession.Headers)) {
            if ([object]::ReferenceEquals($frame.Session, $WebSession)) {
                return $frame.Defaults
            }
            return @{ Headers = $frame.Defaults.Headers; UserAgent = $WebSession.UserAgent }
        }
    }
    return @{ Headers = $WebSession.Headers; UserAgent = $WebSession.UserAgent }
}

function Copy-PurviewSessionHeader {
    param(
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,
        [hashtable]$Defaults,
        [hashtable]$Overrides
    )

    $source = $Defaults.Headers
    $comparer = $source.psbase.Comparer ?? [StringComparer]::OrdinalIgnoreCase
    $copy = [Collections.Generic.Dictionary[string,string]]::new($comparer)
    $active = $script:purviewPortalSession
    $sharesActiveHeaders = $active -and -not [object]::ReferenceEquals($WebSession, $active) -and (
        [object]::ReferenceEquals($source, $active.Headers) -or
        [object]::ReferenceEquals($source, (Get-PurviewSessionDefault -WebSession $active).Headers)
    )
    foreach ($key in $source.psbase.Keys) {
        # HTTP overrides are case-insensitive even with an ordinal dictionary.
        if ($Overrides -and $key -in $Overrides.psbase.Keys) { continue }
        if ($sharesActiveHeaders -and $key -in 'tenantid', 'x-tid') { continue }
        $copy[$key] = $source[$key]
    }
    return $copy
}

function Copy-PurviewSessionForSingleAttempt {
    param([Microsoft.PowerShell.Commands.WebRequestSession]$WebSession)

    # Resolve aliases on the original session before cloning loses that identity.
    $defaults = Get-PurviewSessionDefault -WebSession $WebSession
    $copy = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
    $copy.Headers = Copy-PurviewSessionHeader -WebSession $WebSession -Defaults $defaults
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
        [hashtable]$Request
    )

    # Invoke-WebRequest mutates Headers and UserAgent before transport, even
    # on failure. Nested calls inherit defaults but unwind to their caller.
    $session = $Request.WebSession
    $defaults = Get-PurviewSessionDefault -WebSession $session
    $frame = @{
        Session = $session
        Defaults = $defaults
        PriorHeaders = $session.Headers
        PriorAgent = $session.UserAgent
        RequestHeaders = Copy-PurviewSessionHeader -WebSession $session -Defaults $defaults -Overrides $Request.Headers
    }
    $script:purviewRequestFrames.Add($frame)
    try {
        $session.Headers = $frame.RequestHeaders
        $session.UserAgent = $defaults.UserAgent ?? [NullString]::Value
        Invoke-WebRequest @Request
    }
    finally {
        $null = $script:purviewRequestFrames.Remove($frame)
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
            if ($key -in 'tenantid', 'x-tid', 'Authorization', 'Proxy-Authorization', 'Cookie', 'x-xsrf-token', 'x-ms-continuationtoken') {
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
    $null = Invoke-PurviewSessionWebRequest -Request $request
}
