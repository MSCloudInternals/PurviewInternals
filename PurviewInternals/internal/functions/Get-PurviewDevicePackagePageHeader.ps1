function Get-PurviewDevicePackagePageHeader {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [ValidateSet('Onboarding', 'Offboarding')]
        [string]$PackageType = 'Onboarding',

        [string]$TenantId,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession
    )

    $refererPath = if ($PackageType -eq 'Offboarding') {
        '/settings/deviceoffboarding'
    }
    else {
        '/settings/deviceonboarding'
    }

    $clientPage = if ($PackageType -eq 'Offboarding') {
        'Offboarding@wicd-cloud'
    }
    else {
        'Onboarding@wicd-cloud'
    }

    return Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath $refererPath -ClientPage $clientPage -ClientPackageVersion '20260515.1' -WebSession $WebSession
}
