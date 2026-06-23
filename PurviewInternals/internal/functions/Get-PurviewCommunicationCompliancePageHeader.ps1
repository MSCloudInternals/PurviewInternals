function Get-PurviewCommunicationCompliancePageHeader {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string]$TenantId,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession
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

    $refererPath = '/settings/application-settings/cc'
    if (-not [string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        $refererPath = '/settings/application-settings/cc?tid={0}' -f [uri]::EscapeDataString($resolvedTenantId)
    }

    $headers = Get-PurviewPortalRequestHeader -TenantId $resolvedTenantId -RefererPath $refererPath -ClientPage 'settings_appview@scc-runtime' -ClientPackageVersion '1.1.722.14' -WebSession $WebSession
    if (-not [string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        $headers['x-anchormailbox'] = 'APP:SupervisionPolicy@{0}' -f $resolvedTenantId
    }

    return $headers
}
