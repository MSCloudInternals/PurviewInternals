function Clear-PurviewAuthErrorHistory {
    param($Previous)

    while ($global:Error.Count -gt 0 -and -not [object]::ReferenceEquals($global:Error[0], $Previous)) {
        $global:Error.RemoveAt(0)
    }
}

function Get-PurviewResponseLocation {
    param($Response)

    if ($Response.StatusCode -notin 301, 302, 303, 307, 308) { return }
    $locations = @($Response.Headers.Location)
    if (-not $Response.Headers.Location -and $Response.BaseResponse) {
        $locations = @($Response.BaseResponse.Headers.Location)
    }
    if ($locations.Count -eq 1 -and -not [string]::IsNullOrWhiteSpace([string]$locations[0])) {
        return [string]$locations[0]
    }
}

function Invoke-PurviewIsolatedAuthRequest {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'The request and switches are read by the isolated script block in this scope.')]
    param(
        [Parameter(Mandatory)][hashtable]$Request,
        [switch]$Rest,
        [switch]$SessionTransport,
        [switch]$AllowHttpErrorResponse
    )

    $result = @{ Response = $null; Failure = $null }
    $null = {
        # PowerShell can add transport records that ErrorVariable does not capture.
        $previous = if ($global:Error.Count -gt 0) { $global:Error[0] } else { $null }
        $transportErrors = @()
        try {
            $Request.Debug = $false
            $Request.Verbose = $false
            $Request.ErrorAction = 'SilentlyContinue'
            if (-not $Request.ContainsKey('ConnectionTimeoutSeconds')) { $Request.ConnectionTimeoutSeconds = 20 }
            if (-not $Request.ContainsKey('OperationTimeoutSeconds')) { $Request.OperationTimeoutSeconds = 30 }
            if ($Rest) {
                $result.Response = Invoke-RestMethod @Request -ErrorVariable transportErrors
            }
            elseif ($SessionTransport) {
                $result.Response = Invoke-PurviewSessionWebRequest -Request $Request -ErrorVariable transportErrors
            }
            else {
                $Request.SkipHttpErrorCheck = $true
                $result.Response = Invoke-WebRequest @Request -ErrorVariable transportErrors
            }

            $status = $result.Response.StatusCode
            foreach ($record in $transportErrors) {
                if ($record.FullyQualifiedErrorId -eq 'MaximumRedirectExceeded,Microsoft.PowerShell.Commands.InvokeWebRequestCommand' -and
                    $Request.MaximumRedirection -eq 0 -and $status -in 301, 302, 303, 307, 308) {
                    continue
                }
                $result.Failure = Get-PurviewSafeFailureDetail -ErrorRecord $record
                break
            }
            if (-not $Rest -and $null -ne $status -and
                ($status -lt 200 -or $status -ge 600 -or ($status -ge 400 -and -not $AllowHttpErrorResponse))) {
                $result.Failure = "HTTP $([int]$status)."
            }
        }
        catch {
            $result.Failure = Get-PurviewSafeFailureDetail -ErrorRecord $_
        }
        finally {
            Clear-PurviewAuthErrorHistory -Previous $previous
        }
    }.InvokeReturnAsIs()

    if ($result.Failure -or $null -eq $result.Response) {
        throw "Authentication web request failed. $($result.Failure)".TrimEnd()
    }
    return $result.Response
}

function Invoke-PurviewRedirectCapturingWebRequest {
    param(
        [Parameter(Mandatory)][string]$Uri,
        [Parameter(Mandatory)][string]$Method,
        [Alias('WebSession')][Microsoft.PowerShell.Commands.WebRequestSession]$Session,
        $Body,
        $Headers,
        [string]$ContentType,
        [string]$UserAgent,
        [int]$MaximumRedirection = 0,
        [switch]$AllowHttpErrorResponse
    )

    $request = @{ Uri = $Uri; Method = $Method; MaximumRedirection = $MaximumRedirection }
    if ($Session) { $request.WebSession = $Session }
    if ($null -ne $Body) { $request.Body = $Body }
    if ($Headers) { $request.Headers = $Headers }
    if ($ContentType) { $request.ContentType = $ContentType }
    if ($UserAgent) { $request.UserAgent = $UserAgent }
    return Invoke-PurviewIsolatedAuthRequest -Request $request -AllowHttpErrorResponse:$AllowHttpErrorResponse
}

function Invoke-PurviewAuthRestMethod {
    param(
        [Parameter(Mandatory)][string]$Uri,
        [string]$Method = 'Get',
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,
        $Headers,
        $Body,
        [string]$ContentType,
        [int]$TimeoutSec
    )

    $request = @{} + $PSBoundParameters
    if ($TimeoutSec) {
        $request.Remove('TimeoutSec')
        $request.ConnectionTimeoutSeconds = $TimeoutSec
        $request.OperationTimeoutSeconds = $TimeoutSec
    }
    $request.MaximumRedirection = 0
    return Invoke-PurviewIsolatedAuthRequest -Request $request -Rest
}

function Invoke-PurviewEntraPageRequest {
    param(
        [string]$Uri,
        [string]$Method = 'Get',
        [Microsoft.PowerShell.Commands.WebRequestSession]$Session,
        $Body,
        $Headers,
        [string]$UserAgent,
        [switch]$AllowHttpErrorResponse
    )

    $current = Assert-PurviewPasskeyEntraUri $Uri
    for ($hop = 0; $hop -le 10; $hop++) {
        $response = Invoke-PurviewRedirectCapturingWebRequest -Uri $current.AbsoluteUri -Method $Method -Session $Session -Body $Body -Headers $Headers -UserAgent $UserAgent -AllowHttpErrorResponse:$AllowHttpErrorResponse
        if ($response.StatusCode -notin 300..399) { return $response }
        $location = Get-PurviewResponseLocation -Response $response
        $next = $null
        if (-not $location -or -not [uri]::TryCreate($current, $location, [ref]$next)) {
            throw 'Entra returned an invalid redirect.'
        }
        if ($Method -eq 'Post' -and $response.StatusCode -in 307, 308) {
            throw 'Entra refused a POST-preserving redirect.'
        }
        $current = Assert-PurviewPasskeyEntraUri $next.AbsoluteUri
        $Method = 'Get'
        $Body = $null
    }
    throw 'Entra exceeded the sign-in redirect limit.'
}
