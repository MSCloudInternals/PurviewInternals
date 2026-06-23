function Get-PurviewEndpointDlpBusinessJustificationSetting {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $endpointSettings = Get-PurviewEndpointDlpSetting -TenantId $TenantId
    $modeId = $endpointSettings.BusinessJustificationModeId

    $description = switch ([string]$modeId) {
        '1' { 'Show default options and custom text box' }
        '2' { 'Only show default options' }
        '3' { 'Only show custom text box' }
        default { $null }
    }

    return [pscustomobject][ordered]@{
        Mode        = $endpointSettings.BusinessJustificationMode
        ModeId      = $modeId
        Description = $description
        RawSetting  = @($endpointSettings.SettingsByName['CustomBusinessJustificationNotification'])[0]
    }
}
