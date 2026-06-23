function Get-PurviewRemovableMediaGroup {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [string]$Name,

        [string]$Id,

        [string]$TenantId
    )

    $headers = Get-PurviewEndpointDlpPageHeader -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers

    $output = foreach ($group in @($state.RemovableMediaGroups)) {
        $devices = foreach ($device in @($group.removableMedia)) {
            [pscustomobject][ordered]@{
                Alias              = [string]$device.alias
                SerialNumberId     = if ($device.PSObject.Properties.Name -contains 'serialNumberId') { [string]$device.serialNumberId } else { $null }
                ProductId          = if ($device.PSObject.Properties.Name -contains 'removableMediaPID') { [string]$device.removableMediaPID } else { $null }
                VendorId           = if ($device.PSObject.Properties.Name -contains 'removableMediaVID') { [string]$device.removableMediaVID } else { $null }
                DeviceId           = if ($device.PSObject.Properties.Name -contains 'deviceId') { [string]$device.deviceId } else { $null }
                DeviceInstancePath = if ($device.PSObject.Properties.Name -contains 'deviceInstancePath') { [string]$device.deviceInstancePath } else { $null }
                HardwareId         = if ($device.PSObject.Properties.Name -contains 'hardwareId') { [string]$device.hardwareId } else { $null }
                FriendlyName       = if ($device.PSObject.Properties.Name -contains 'friendlyName') { [string]$device.friendlyName } else { $null }
                Raw                = $device
            }
        }

        [pscustomobject][ordered]@{
            Name          = [string]$group.groupName
            Id            = if ($group.PSObject.Properties.Name -contains 'groupId') { [string]$group.groupId } else { $null }
            DeviceCount   = @($devices).Count
            RemovableMedia = @($devices)
            Raw           = $group
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.Name -like $Name })
    }

    if (-not [string]::IsNullOrWhiteSpace($Id)) {
        $output = @($output | Where-Object { $_.Id -eq $Id })
    }

    return @($output)
}
