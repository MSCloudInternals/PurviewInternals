function Get-PurviewLoginPageConfig {
    <#
    .SYNOPSIS
        Parses the ESTS $Config JSON block from an Entra sign-in page.
    #>
    [OutputType([pscustomobject], [hashtable])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Content,

        [switch]$AsHashtable
    )

    $json = Get-PurviewEntraConfigurationJson -Content $Content
    $result = @{}
    $null = {
        $previous = if ($global:Error.Count -gt 0) { $global:Error[0] }
        $document = $null
        try {
            $document = [System.Text.Json.JsonDocument]::Parse($json)
            if ($document.RootElement.ValueKind -ne 'Object') { throw 'Expected an Entra configuration object.' }
            Assert-PurviewUniqueAuthJsonProperty -Element $document.RootElement
            $result.Decoded = ConvertFrom-Json -InputObject $json -Depth 32 -AsHashtable -NoEnumerate -ErrorAction Stop
        }
        catch { $result.Failed = $true }
        finally {
            if ($document) { $document.Dispose() }
            Clear-PurviewAuthErrorHistory -Previous $previous
        }
    }.InvokeReturnAsIs()
    if ($result.Failed) { throw 'Entra login returned malformed configuration JSON or ambiguous configuration fields.' }

    if (-not $AsHashtable) { return [pscustomobject]$result.Decoded }
    $state = @{}
    foreach ($name in $result.Decoded.psbase.Keys) { $state[$name] = $result.Decoded[$name] }
    return $state
}

function Assert-PurviewUniqueAuthJsonProperty {
    param([System.Text.Json.JsonElement]$Element)

    if ($Element.ValueKind -eq 'Object') {
        $names = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($property in $Element.EnumerateObject()) {
            if (-not $names.Add($property.Name)) { throw 'Ambiguous Entra configuration fields.' }
            Assert-PurviewUniqueAuthJsonProperty -Element $property.Value
        }
    }
    elseif ($Element.ValueKind -eq 'Array') {
        foreach ($item in $Element.EnumerateArray()) { Assert-PurviewUniqueAuthJsonProperty -Element $item }
    }
}

function Get-PurviewEntraConfigurationJson {
    param([string]$Content)

    if ($Content.TrimStart().StartsWith('{')) { return $Content }
    $assignmentMatch = [regex]::Match($Content, '\$Config\s*=\s*\{')
    if (-not $assignmentMatch.Success) {
        throw 'Failed to parse the ESTS page configuration block.'
    }

    $startIndex = $assignmentMatch.Index + $assignmentMatch.Length - 1
    $depth = 0
    $inString = $false
    $isEscaped = $false
    $endIndex = -1

    for ($index = $startIndex; $index -lt $Content.Length; $index++) {
        $character = $Content[$index]

        if ($isEscaped) {
            $isEscaped = $false
            continue
        }

        if ($character -eq '\') {
            if ($inString) {
                $isEscaped = $true
            }

            continue
        }

        if ($character -eq '"') {
            $inString = -not $inString
            continue
        }

        if ($inString) {
            continue
        }

        if ($character -eq '{') {
            $depth++
            continue
        }

        if ($character -eq '}') {
            $depth--
            if ($depth -eq 0) {
                $endIndex = $index
                break
            }
        }
    }

    if ($endIndex -lt $startIndex) {
        throw 'Failed to parse the ESTS page configuration block.'
    }

    return $Content.Substring($startIndex, $endIndex - $startIndex + 1)
}
