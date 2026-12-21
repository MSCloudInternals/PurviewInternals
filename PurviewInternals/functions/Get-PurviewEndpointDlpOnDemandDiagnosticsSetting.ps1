function Get-PurviewEndpointDlpOnDemandDiagnosticsSetting {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'DeviceDiagnostics' -TenantId $TenantId
    $response = Invoke-PurviewPageRequest -Method Get -Path '/apiproxy/edlp/dlpInternalApi/api/cloud/dlp/logCollectionsSetting' -Headers $headers

    return [pscustomobject][ordered]@{
        Enabled     = [bool]$response.isEnabled
        Description = if ($response.isEnabled) {
            'On-demand diagnostics collection (preview) is enabled for endpoint DLP devices.'
        }
        else {
            'On-demand diagnostics collection (preview) is disabled for endpoint DLP devices.'
        }
        Raw         = $response
    }
}
