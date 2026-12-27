function Get-PurviewEndpointDlpOnboardedServerSetting {
    <#
    .SYNOPSIS
    Gets Endpoint DLP onboarded server settings from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpOnboardedServerSetting | Select-Object Enabled

    Checks whether onboarded servers are covered by Endpoint DLP.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $endpointSettings = Get-PurviewEndpointDlpSetting -TenantId $TenantId

    return [pscustomobject][ordered]@{
        Enabled    = $endpointSettings.OnboardedServerSupportEnabled
        Description = if ($endpointSettings.OnboardedServerSupportEnabled) {
            'Endpoint DLP is enabled for all servers that are onboarded in your organization.'
        }
        else {
            'Endpoint DLP is disabled for onboarded servers in your organization.'
        }
        RawSetting = @($endpointSettings.SettingsByName['serverDlpEnabled'])[0]
    }
}
