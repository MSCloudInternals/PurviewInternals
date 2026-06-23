function Get-PurviewDataConnectorPageHeader {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string]$TenantId,

        [switch]$Ingestion,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession
    )

    $headers = Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath '/settings/dataconnector_allconnectors' -ClientPage 'dataconnector_allconnectors@datagovernance' -ClientPackageVersion '1.1.722.14' -WebSession $WebSession
    if ($Ingestion) {
        $headers['x-servicetype'] = 'Ingestion'
    }

    return $headers
}
