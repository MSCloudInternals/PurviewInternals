function ConvertTo-PurviewDlpFileQuarantineSetting {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Record
    )

    $rawSetting = if ($record.PSObject.Properties.Name -contains 'SpoQuarantineFileSettings') {
        ConvertFrom-PurviewJsonValue -Value $record.SpoQuarantineFileSettings
    }
    else {
        $null
    }

    $location = if ($null -ne $rawSetting -and $rawSetting.PSObject.Properties.Name -contains 'SpoQuarantineLocation') {
        [string]$rawSetting.SpoQuarantineLocation
    }
    else {
        $null
    }

    $message = if ($null -ne $rawSetting -and $rawSetting.PSObject.Properties.Name -contains 'SpoQuarantineText') {
        [string]$rawSetting.SpoQuarantineText
    }
    else {
        $null
    }

    $enabled = -not [string]::IsNullOrWhiteSpace($location)

    return [pscustomobject][ordered]@{
        Enabled     = $enabled
        Location    = $location
        Message     = $message
        Description = if ($enabled) {
            'SharePoint-based DLP file quarantine is configured.'
        }
        else {
            'SharePoint-based DLP file quarantine is not configured.'
        }
        Raw         = $rawSetting
    }
}
