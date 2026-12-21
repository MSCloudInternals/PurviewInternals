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

    $headers = Get-PurviewPageHeader -Page 'DevicePackage' -PackageType $PackageType -TenantId $TenantId
    $response = Invoke-PurviewRegisteredRoute -Name $routeName -Headers $headers -TenantId $TenantId
    $invalidDescriptor = 'Purview returned an unrecognized package descriptor.'
    if ($response -isnot [string]) {
        throw $invalidDescriptor
    }

    # The download URL can contain semicolons.
    $lastSeparatorIndex = $response.LastIndexOf(';')
    if ($lastSeparatorIndex -le 0) {
        throw $invalidDescriptor
    }

    $penultimateSeparatorIndex = $response.LastIndexOf(';', $lastSeparatorIndex - 1)
    if ($penultimateSeparatorIndex -le 0) {
        throw $invalidDescriptor
    }

    $downloadUrl = $response.Substring(0, $penultimateSeparatorIndex)
    $timestamp = $response.Substring($penultimateSeparatorIndex + 1, $lastSeparatorIndex - $penultimateSeparatorIndex - 1)
    $tokenKind = $response.Substring($lastSeparatorIndex + 1)
    $culture = [System.Globalization.CultureInfo]::InvariantCulture
    $downloadUri = $null
    $generatedAt = [datetime]::MinValue
    $downloadTokenKind = 0
    if (-not [uri]::TryCreate($downloadUrl, [System.UriKind]::Absolute, [ref]$downloadUri) -or
        $downloadUri.Scheme -notin 'http', 'https' -or -not $downloadUri.IsWellFormedOriginalString() -or
        -not [datetime]::TryParse($timestamp, $culture, [System.Globalization.DateTimeStyles]::None, [ref]$generatedAt) -or
        -not [int]::TryParse($tokenKind, [System.Globalization.NumberStyles]::Integer, $culture, [ref]$downloadTokenKind)) {
        throw $invalidDescriptor
    }

    return [pscustomobject][ordered]@{
        PSTypeName   = 'PurviewPortal.DevicePackage'
        PackageType      = $PackageType
        DownloadUri      = $downloadUri
        GeneratedAt      = $generatedAt
        DownloadTokenKind = $downloadTokenKind
        Raw              = $response
    }
}
