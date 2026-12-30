function Get-PurviewDevicePackage {
    <#
    .SYNOPSIS
    Gets device packages from Purview.

    .EXAMPLE
    Get-PurviewDevicePackage -PackageType Onboarding | Select-Object PackageType, GeneratedAt

    Checks when an onboarding package was generated without displaying its download link.
    #>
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
    $response = Invoke-PurviewRegisteredRoute -Name $routeName -Headers $headers -TenantId $TenantId -PreserveJsonArray
    $invalidDescriptor = 'Purview returned an unrecognized package descriptor.'
    if ($response -isnot [string]) {
        throw $invalidDescriptor
    }

    $downloadUrl = $response
    $generatedAt = $null
    $downloadTokenKind = $null

    # A legacy descriptor can contain semicolons inside its download URL.
    $lastSeparatorIndex = $response.LastIndexOf(';')
    if ($lastSeparatorIndex -ge 0) {
        $penultimateSeparatorIndex = if ($lastSeparatorIndex -gt 0) {
            $response.LastIndexOf(';', $lastSeparatorIndex - 1)
        }
        if ($penultimateSeparatorIndex -le 0) {
            throw $invalidDescriptor
        }

        $downloadUrl = $response.Substring(0, $penultimateSeparatorIndex)
        $timestamp = $response.Substring($penultimateSeparatorIndex + 1, $lastSeparatorIndex - $penultimateSeparatorIndex - 1)
        $tokenKind = $response.Substring($lastSeparatorIndex + 1)
        $culture = [System.Globalization.CultureInfo]::InvariantCulture
        $generatedAt = [datetime]::MinValue
        $downloadTokenKind = 0
        if (-not [datetime]::TryParse($timestamp, $culture, [System.Globalization.DateTimeStyles]::None, [ref]$generatedAt) -or
            -not [int]::TryParse($tokenKind, [System.Globalization.NumberStyles]::Integer, $culture, [ref]$downloadTokenKind)) {
            throw $invalidDescriptor
        }
    }

    $downloadUri = $null
    if ($downloadUrl -match '[\s\p{Cc}]' -or
        -not [uri]::TryCreate($downloadUrl, [System.UriKind]::Absolute, [ref]$downloadUri) -or
        $downloadUri.Scheme -notin 'http', 'https' -or $downloadUri.UserInfo -or
        -not $downloadUri.IsWellFormedOriginalString()) {
        throw $invalidDescriptor
    }

    return [pscustomobject][ordered]@{
        PSTypeName        = 'PurviewPortal.DevicePackage'
        PackageType       = $PackageType
        DownloadUri       = $downloadUri
        GeneratedAt       = $generatedAt
        DownloadTokenKind = $downloadTokenKind
        Raw               = $response
    }
}
