function Get-PurviewNodocSpecCandidate {
    <#
    .SYNOPSIS
    Finds candidate Purview routes in local NoDoc specifications.

    .EXAMPLE
    Get-PurviewNodocSpecCandidate -SpecPath './specifications' -Surface Proxy

    Lists proxy routes from a local specification directory.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string[]]$SpecPath,

        [ValidateSet('All', 'Portal', 'Proxy', 'Service')]
        [string]$Surface = 'All'
    )

    function Get-DefaultSpecPath {
        $defaultPaths = @(
            'C:\GitHub\nodoc\specifications\nodoc-purview\specification',
            'C:\GitHub\nodoc\specifications\nodoc-purview-portal\specification'
        )

        return @($defaultPaths | Where-Object { Test-Path -LiteralPath $_ })
    }

    function Get-PathSurface {
        param(
            [Parameter(Mandatory)]
            [string]$RoutePath
        )

        if ($RoutePath -match '^https://api\.purview-service\.microsoft\.com/') {
            return 'Service'
        }

        if ($RoutePath.StartsWith('/api/')) {
            return 'Portal'
        }

        return 'Proxy'
    }

    function Get-RouteFamily {
        param(
            [Parameter(Mandatory)]
            [string]$RoutePath
        )

        if ($RoutePath -match '^https://api\.purview-service\.microsoft\.com/') {
            $servicePath = ([uri]$RoutePath).AbsolutePath.Trim('/')
            return $servicePath.Split('/')[0].ToLowerInvariant()
        }

        if ($RoutePath.StartsWith('/api/')) {
            $segments = $RoutePath.Trim('/').Split('/')
            if ($segments.Length -ge 2) {
                return $segments[1].ToLowerInvariant()
            }

            return 'api'
        }

        return $RoutePath.Trim('/').Split('/')[0].ToLowerInvariant()
    }

    function Complete-CandidateRecord {
        param(
            [hashtable]$Candidate
        )

        if (-not $Candidate -or -not $Candidate.Path) {
            return $null
        }

        $candidateSurface = Get-PathSurface -RoutePath $Candidate.Path
        if ($Surface -ne 'All' -and $candidateSurface -ne $Surface) {
            return $null
        }

        return [pscustomobject]@{
            SourceFile  = $Candidate.SourceFile
            Path        = $Candidate.Path
            Surface     = $candidateSurface
            Family      = Get-RouteFamily -RoutePath $Candidate.Path
            OperationId = $Candidate.OperationId
            Summary     = $Candidate.Summary
            Confidence  = if ($Candidate.Confidence) { $Candidate.Confidence } else { 'unknown' }
        }
    }

    $resolvedSpecPaths = if ($SpecPath) { $SpecPath } else { Get-DefaultSpecPath }
    if (-not $resolvedSpecPaths -or $resolvedSpecPaths.Count -eq 0) {
        $artifactPath = Get-PurviewSpecCandidateArtifactPath
        if (-not (Test-Path -LiteralPath $artifactPath)) {
            throw 'No nodoc spec paths were supplied and the fallback spec candidate artifact was not found.'
        }

        $artifactCandidates = (Get-Content -LiteralPath $artifactPath -Raw).TrimStart([char]0xFEFF) | ConvertFrom-Json -Depth 50
        if ($Surface -eq 'All') {
            return $artifactCandidates
        }

        return @($artifactCandidates | Where-Object surface -eq $Surface)
    }

    $candidateRecords = [System.Collections.Generic.List[object]]::new()

    foreach ($pathEntry in $resolvedSpecPaths) {
        $files = if ((Test-Path -LiteralPath $pathEntry -PathType Leaf)) {
            @(Get-Item -LiteralPath $pathEntry)
        }
        else {
            @(Get-ChildItem -LiteralPath $pathEntry -Recurse -File | Where-Object { $_.Extension -in @('.yml', '.yaml') })
        }

        foreach ($file in $files) {
            $currentCandidate = $null
            foreach ($line in Get-Content -LiteralPath $file.FullName) {
                if ($line -match '^\s{0,4}(?<path>/[^:]+):\s*$') {
                    $completedCandidate = Complete-CandidateRecord -Candidate $currentCandidate
                    if ($completedCandidate) {
                        $candidateRecords.Add($completedCandidate) | Out-Null
                    }

                    $currentCandidate = @{
                        SourceFile = $file.FullName
                        Path       = $matches['path']
                    }
                    continue
                }

                if (-not $currentCandidate) {
                    continue
                }

                if (-not $currentCandidate.OperationId -and $line -match '^\s+operationId:\s*(?<value>.+?)\s*$') {
                    $currentCandidate.OperationId = $matches['value']
                    continue
                }

                if (-not $currentCandidate.Summary -and $line -match '^\s+summary:\s*(?<value>.+?)\s*$') {
                    $currentCandidate.Summary = $matches['value']
                    continue
                }

                if (-not $currentCandidate.Confidence -and $line -match '^\s+confidence:\s*(?<value>.+?)\s*$') {
                    $currentCandidate.Confidence = $matches['value']
                    continue
                }
            }

            $completedCandidate = Complete-CandidateRecord -Candidate $currentCandidate
            if ($completedCandidate) {
                $candidateRecords.Add($completedCandidate) | Out-Null
            }
        }
    }

    return @(
        $candidateRecords |
            Group-Object Path |
            ForEach-Object {
                $_.Group |
                    Sort-Object @{
                        Expression = { if ($_.OperationId) { 0 } else { 1 } }
                    }, @{
                        Expression = { if ($_.Confidence -eq 'high') { 0 } elseif ($_.Confidence -eq 'medium') { 1 } else { 2 } }
                    }, SourceFile |
                    Select-Object -First 1
            } |
            Sort-Object Surface, Family, Path
    )
}
