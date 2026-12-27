function Get-PurviewInformationBarrierAnalyticsSetting {
    <#
    .SYNOPSIS
    Gets information barrier analytics settings from Purview.

    .EXAMPLE
    Get-PurviewInformationBarrierAnalyticsSetting | Select-Object RiskSpotlightingAnalyticsEnabled

    Checks whether risk spotlighting analytics are enabled.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'InformationBarrier' -TenantId $TenantId -RefererPath '/informationbarrier/overview'
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewInformationBarrierAnalyticsSetting' -Headers $headers -TenantId $TenantId

    if ($response.ErrorData.ErrorMessage) {
        throw "Information Barriers overview settings are unavailable. $($response.ErrorData.ErrorMessage)"
    }

    $record = @($response.ResultData)[0]
    if ($null -eq $record) {
        return [pscustomobject][ordered]@{
            TenantId                         = $null
            RiskSpotlightingAnalyticsEnabled = $null
            Description                      = 'Information Barriers analytics settings are not available.'
            RawTenantSettings                = $null
            Raw                              = $null
            RawResponse                      = $response
        }
    }

    $tenantSettings = if ($record.PSObject.Properties.Name -contains 'TenantSettings') {
        ConvertFrom-PurviewJsonValue -Value $record.TenantSettings
    }
    else {
        $null
    }

    $riskSpotlightingEnabled = if ($null -ne $tenantSettings -and $tenantSettings.PSObject.Properties.Name -contains 'IsRiskSpotlightingAnalyticsEnabled') {
        ConvertFrom-PurviewBooleanValue $tenantSettings.IsRiskSpotlightingAnalyticsEnabled
    }
    else {
        $null
    }

    return [pscustomobject][ordered]@{
        TenantId                         = if ($record.PSObject.Properties.Name -contains 'TenantId') { [string]$record.TenantId } else { $null }
        RiskSpotlightingAnalyticsEnabled = $riskSpotlightingEnabled
        Description                      = if ($riskSpotlightingEnabled -eq $true) {
            'Information Barriers risk spotlighting analytics is enabled.'
        }
        elseif ($riskSpotlightingEnabled -eq $false) {
            'Information Barriers risk spotlighting analytics is disabled.'
        }
        else {
            'Information Barriers analytics settings are not available.'
        }
        RawTenantSettings                = $tenantSettings
        Raw                              = $record
        RawResponse                      = $response
    }
}
