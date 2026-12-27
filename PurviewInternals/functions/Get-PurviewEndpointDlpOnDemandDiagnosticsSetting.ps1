function Get-PurviewEndpointDlpOnDemandDiagnosticsSetting {
    <#
    .SYNOPSIS
    Gets Endpoint DLP on-demand diagnostics settings from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpOnDemandDiagnosticsSetting

    Returns the current Endpoint DLP on-demand diagnostics setting for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'DeviceDiagnostics' -TenantId $TenantId
    $response = Invoke-PurviewPageRequest -Method Get -Path '/apiproxy/edlp/dlpInternalApi/api/cloud/dlp/logCollectionsSetting' -Headers $headers

    $isEnabled = ConvertFrom-PurviewBooleanValue $response.isEnabled
    return [pscustomobject][ordered]@{
        Enabled     = $isEnabled
        Description = if ($null -eq $isEnabled) {
            $null
        }
        elseif ($isEnabled) {
            'On-demand diagnostics collection (preview) is enabled for endpoint DLP devices.'
        }
        else {
            'On-demand diagnostics collection (preview) is disabled for endpoint DLP devices.'
        }
        Raw         = $response
    }
}
