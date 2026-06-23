function Get-PurviewJustInTimeProtectionPageHeader {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string]$TenantId,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [switch]$ForAdminCommand
    )

    $resolvedTenantId = if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
        $TenantId
    }
    elseif ($script:purviewPortalConnection -and $script:purviewPortalConnection.PSObject.Properties['TenantId']) {
        [string]$script:purviewPortalConnection.TenantId
    }
    else {
        $null
    }

    $refererPath = '/settings/application-settings/datalossprevention?settingid=JustInTimeProtectionSettings'
    if (-not [string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        $refererPath = '{0}&tid={1}' -f $refererPath, [uri]::EscapeDataString($resolvedTenantId)
    }

    $headers = Get-PurviewPortalRequestHeader -TenantId $resolvedTenantId -RefererPath $refererPath -ClientPage 'settings_appview@scc-runtime' -ClientPackageVersion '1.1.722.14' -WebSession $WebSession
    if ($ForAdminCommand) {
        $headers['x-servicetype'] = 'Ucc'
    }

    return $headers
}
