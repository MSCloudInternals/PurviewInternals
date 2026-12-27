function Get-PurviewEndpointDlpBusinessJustificationSetting {
    <#
    .SYNOPSIS
    Gets Endpoint DLP business justification settings from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpBusinessJustificationSetting | Select-Object Mode, Description

    Shows which justification choices users see when overriding a restriction.
    #>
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
