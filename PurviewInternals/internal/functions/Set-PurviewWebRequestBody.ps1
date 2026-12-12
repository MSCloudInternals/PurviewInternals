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
        $Request.Body = ConvertTo-Json -InputObject $body -Depth 20 -Compress
    }
}
