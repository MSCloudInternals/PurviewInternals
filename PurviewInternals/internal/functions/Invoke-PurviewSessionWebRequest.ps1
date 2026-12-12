function Invoke-PurviewSessionWebRequest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable]$Request
    )

    # Invoke-WebRequest writes -Headers into the session before transport, even on
    # failure. Detach only the dictionary so cookies and transport state stay live.
    $session = $Request.WebSession
    $originalHeaders = $session.Headers
    $originalAgent = $session.UserAgent
    $comparer = $originalHeaders.psbase.Comparer ?? [StringComparer]::OrdinalIgnoreCase
    $requestHeaders = [Collections.Generic.Dictionary[string,string]]::new($comparer)
    $sharesActiveHeaders = $script:purviewPortalSession -and
        -not [object]::ReferenceEquals($session, $script:purviewPortalSession) -and
        [object]::ReferenceEquals($originalHeaders, $script:purviewPortalSession.Headers)

    foreach ($key in $originalHeaders.psbase.Keys) {
        # Apply HTTP override names case-insensitively even with an ordinal bag.
        # Preserve distinct unoverridden custom entries and the original comparer.
        if ($key -in $Request.Headers.psbase.Keys) { continue }
        if ($sharesActiveHeaders -and $key -in 'tenantid', 'x-tid') { continue }
        $requestHeaders[$key] = $originalHeaders[$key]
    }

    try {
        $session.Headers = $requestHeaders
        Invoke-WebRequest @Request
    }
    finally {
        # A reconnect can install a different dictionary on this same session.
        if ([object]::ReferenceEquals($session.Headers, $requestHeaders)) {
            $session.Headers = $originalHeaders
            # Request construction also copies a User-Agent header to this property.
            if ($session.UserAgent -cne $originalAgent) {
                $session.UserAgent = $originalAgent ?? [NullString]::Value
            }
        }
    }
}
