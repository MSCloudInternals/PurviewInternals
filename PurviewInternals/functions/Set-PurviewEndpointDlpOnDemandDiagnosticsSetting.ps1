function Set-PurviewEndpointDlpOnDemandDiagnosticsSetting {
    <#
    .SYNOPSIS
    Updates the Endpoint DLP on-demand diagnostics setting in Purview.

    .EXAMPLE
    Set-PurviewEndpointDlpOnDemandDiagnosticsSetting -Enabled $true -WhatIf

    Reads the current configuration and previews the change to the Endpoint DLP on-demand diagnostics setting.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [bool]$Enabled,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $currentSetting = Get-PurviewEndpointDlpOnDemandDiagnosticsSetting -TenantId $TenantId
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        if ($currentSetting.Enabled -eq $Enabled) {
            if ($PassThru) {
                return $currentSetting
            }

            return
        }

        $headers = Get-PurviewPageHeader -Page 'DeviceDiagnostics' -TenantId $TenantId
        $body = [ordered]@{
            isEnabled   = $Enabled
            customError = $true
        }

        $response = $null
        if ($PSCmdlet.ShouldProcess('On-demand diagnostics collection', 'Update Purview endpoint DLP on-demand diagnostics collection setting')) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $response = Invoke-PurviewPageRequest -Method Post -Path '/apiproxy/edlp/dlpInternalApi/api/cloud/dlp/logCollectionsSetting' -Headers $headers -Body $body
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
        }

        if ($PassThru) {
            if ($null -ne $response) {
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

            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $setting = @(Get-PurviewEndpointDlpOnDemandDiagnosticsSetting -TenantId $TenantId)
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            return $setting
        }
    }
}
