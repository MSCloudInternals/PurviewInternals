function Get-PurviewLoginPageConfig {
    <#
    .SYNOPSIS
        Parses the ESTS $Config JSON block from an Entra sign-in page.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Content
    )

    $json = Get-PurviewEntraConfigurationJson -Content $Content
    try {
        return ConvertFrom-Json -InputObject $json -Depth 32 -ErrorAction Stop
    }
    catch {
        $global:Error.Remove($_)
        throw 'The ESTS page configuration contains invalid JSON.'
    }
}


function Get-PurviewEntraConfigurationJson {
    param([AllowEmptyString()][string]$Content, [switch]$AllowJsonObject)

    $assignmentMatch = [regex]::Match($Content, '\$Config\s*=\s*\{')
    if (-not $assignmentMatch.Success) {
        if ($AllowJsonObject -and $Content.TrimStart().StartsWith('{')) { return $Content }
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
