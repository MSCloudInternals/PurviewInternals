function Get-PurviewSharePointAipSetting {
    <#
    .SYNOPSIS
    Gets SharePoint AIP settings from Purview.

    .EXAMPLE
    Get-PurviewSharePointAipSetting | Select-Object EnableAipIntegration, EnableSensitivityLabelForPdf

    Checks SharePoint label integration and PDF labeling support.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    if ([string]::IsNullOrWhiteSpace($TenantId)) {
        $TenantId = (Get-PurviewConnection).TenantId
    }

    $settings = [ordered]@{
        EnableAipIntegration = Invoke-PurviewRegisteredRoute -Name 'GetSharePointAipIntegration' -TenantId $TenantId -PreserveJsonArray
        EnableSensitivityLabelForPdf = Invoke-PurviewRegisteredRoute -Name 'GetSharePointSensitivityLabelForPdf' -TenantId $TenantId -PreserveJsonArray
    }
    if ($Raw) {
        return [pscustomobject]$settings
    }

    $result = [ordered]@{ TenantId = $TenantId }
    foreach ($setting in $settings.GetEnumerator()) {
        $payload = $setting.Value
        $value = $null
        if ($null -eq $payload) { $value = $false }
        elseif ($payload -is [bool]) { $value = $payload }
        elseif ($payload -is [System.Collections.IDictionary]) { $value = $payload['value'] }
        elseif ($payload.PSObject.Properties['value']) { $value = $payload.PSObject.Properties['value'].Value }

        if ($value -isnot [bool]) {
            throw "Purview SharePoint setting '$($setting.Key)' did not return a Boolean value."
        }
        $result[$setting.Key] = $value
    }
    return [pscustomobject]$result
}
