function ConvertTo-PurviewRemovableMediaRecord {
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [object]$InputObject
    )

    process {
        $resolvedObject = if ($InputObject -is [string]) {
            ConvertFrom-PurviewJsonValue -Value $InputObject
        }
        else {
            $InputObject
        }

        if ($null -eq $resolvedObject) {
            throw 'A removable media entry cannot be null.'
        }

        $propertyBag = @{}
        foreach ($property in @($resolvedObject.PSObject.Properties)) {
            $propertyBag[$property.Name] = $property.Value
        }

        $alias = $null
        foreach ($candidateName in @('Alias', 'alias')) {
            if ($propertyBag.ContainsKey($candidateName) -and -not [string]::IsNullOrWhiteSpace([string]$propertyBag[$candidateName])) {
                $alias = [string]$propertyBag[$candidateName]
                break
            }
        }

        if ([string]::IsNullOrWhiteSpace($alias)) {
            throw 'Each removable media entry must include Alias.'
        }

        $output = [ordered]@{
            alias = $alias
        }

        $mappedProperties = @(
            @{ OutputName = 'serialNumberId'; Candidates = @('SerialNumberId', 'serialNumberId') },
            @{ OutputName = 'removableMediaPID'; Candidates = @('ProductId', 'UsbProductId', 'USBProductId', 'removableMediaPID') },
            @{ OutputName = 'removableMediaVID'; Candidates = @('VendorId', 'UsbVendorId', 'USBVendorId', 'removableMediaVID') },
            @{ OutputName = 'deviceId'; Candidates = @('DeviceId', 'deviceId') },
            @{ OutputName = 'deviceInstancePath'; Candidates = @('DeviceInstancePath', 'deviceInstancePath') },
            @{ OutputName = 'hardwareId'; Candidates = @('HardwareId', 'hardwareId') },
            @{ OutputName = 'friendlyName'; Candidates = @('FriendlyName', 'FriendlyUsbDeviceName', 'friendlyName') }
        )

        foreach ($mapping in $mappedProperties) {
            foreach ($candidateName in $mapping.Candidates) {
                if ($propertyBag.ContainsKey($candidateName) -and -not [string]::IsNullOrWhiteSpace([string]$propertyBag[$candidateName])) {
                    $output[$mapping.OutputName] = [string]$propertyBag[$candidateName]
                    break
                }
            }
        }

        foreach ($property in @($resolvedObject.PSObject.Properties)) {
            if ($output.Contains($property.Name)) {
                continue
            }

            if ($property.Name -cmatch '^(alias|serialNumberId|removableMediaPID|removableMediaVID|deviceId|deviceInstancePath|hardwareId|friendlyName)$') {
                $output[$property.Name] = $property.Value
            }
        }

        if ($output.Keys.Count -le 1) {
            throw "Removable media entry '$alias' must include at least one identifier such as SerialNumberId or ProductId."
        }

        return $output
    }
}
