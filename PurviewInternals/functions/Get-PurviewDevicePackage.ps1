function Get-PurviewDevicePackage {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateSet('Onboarding', 'Offboarding')]
        [string]$PackageType = 'Onboarding',

        [string]$TenantId
    )

    $routeName = if ($PackageType -eq 'Offboarding') {
        'GetPurviewDeviceOffboardingPackage'
    }
    else {
        'GetPurviewDeviceOnboardingPackage'
    }

    $headers = Get-PurviewDevicePackagePageHeader -PackageType $PackageType -TenantId $TenantId
    $response = [string](Invoke-PurviewRegisteredRoute -Name $routeName -Headers $headers -TenantId $TenantId)
    $segments = [string[]]@()
    if (-not [string]::IsNullOrWhiteSpace($response)) {
        $lastSeparatorIndex = $response.LastIndexOf(';')
        if ($lastSeparatorIndex -gt 0) {
            $penultimateSeparatorIndex = $response.LastIndexOf(';', $lastSeparatorIndex - 1)
            if ($penultimateSeparatorIndex -gt 0) {
                $segments = @(
                    $response.Substring(0, $penultimateSeparatorIndex)
                    $response.Substring($penultimateSeparatorIndex + 1, $lastSeparatorIndex - $penultimateSeparatorIndex - 1)
                    $response.Substring($lastSeparatorIndex + 1)
                )
            }
        }
    }

    $downloadUri = if ($segments.Count -ge 1 -and -not [string]::IsNullOrWhiteSpace($segments[0])) {
        [uri]$segments[0]
    }
    else {
        $null
    }

    $generatedAt = if ($segments.Count -ge 2 -and -not [string]::IsNullOrWhiteSpace($segments[1])) {
        [datetime]::Parse($segments[1], [System.Globalization.CultureInfo]::InvariantCulture)
    }
    else {
        $null
    }

    $downloadTokenKind = if ($segments.Count -ge 3 -and -not [string]::IsNullOrWhiteSpace($segments[2])) {
        [int]$segments[2]
    }
    else {
        $null
    }

    return [pscustomobject][ordered]@{
        PackageType      = $PackageType
        DownloadUri      = $downloadUri
        GeneratedAt      = $generatedAt
        DownloadTokenKind = $downloadTokenKind
        Raw              = $response
    }
}
