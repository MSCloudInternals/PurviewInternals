function Set-PurviewEndpointDlpOnDemandDiagnosticsSetting {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [bool]$Enabled,

        [string]$TenantId,

        [switch]$PassThru
    )

    $currentSetting = Get-PurviewEndpointDlpOnDemandDiagnosticsSetting -TenantId $TenantId
    if ($currentSetting.Enabled -eq $Enabled) {
        if ($PassThru) {
            return $currentSetting
        }

        return
    }

    $headers = Get-PurviewDeviceDiagnosticsPageHeader -TenantId $TenantId
    $body = [ordered]@{
        isEnabled   = $Enabled
        customError = $true
    }

    $response = $null
    if ($PSCmdlet.ShouldProcess('On-demand diagnostics collection', 'Update Purview endpoint DLP on-demand diagnostics collection setting')) {
        $response = Invoke-PurviewPageRequest -Method Post -Path '/apiproxy/edlp/dlpInternalApi/api/cloud/dlp/logCollectionsSetting' -Headers $headers -Body $body
    }

    if ($PassThru) {
        if ($null -ne $response) {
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

        return Get-PurviewEndpointDlpOnDemandDiagnosticsSetting -TenantId $TenantId
    }
}
