function Get-PurviewDataConnectorStatusPageHeader {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string]$TenantId,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession
    )

    $headers = Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath '/settings/dataconnector_myconnectors' -ClientPage 'dataconnector_myconnectors@datagovernance' -ClientPackageVersion '1.1.722.14' -WebSession $WebSession
    $headers['x-servicetype'] = 'Ingestion'
    return $headers
}
