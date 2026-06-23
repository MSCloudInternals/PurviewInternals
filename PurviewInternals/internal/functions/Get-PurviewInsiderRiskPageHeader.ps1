function Get-PurviewInsiderRiskPageHeader {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string]$TenantId,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession
    )

    $headers = Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath '/settings/application-settings/insiderriskmgmt' -ClientPage 'settings_appview@scc-runtime' -ClientPackageVersion '1.1.722.14' -WebSession $WebSession
    $headers['x-aedservice-caller'] = 'InsiderRisk'
    $headers['x-client-flights'] = 'EnableAPDLPEnforceMode,EnableUseOfEntityForIrmCaseUpdate,EnableCWBSendEmailMigrationForIrm,EnableAdminUnitsForPolicy'
    return $headers
}
