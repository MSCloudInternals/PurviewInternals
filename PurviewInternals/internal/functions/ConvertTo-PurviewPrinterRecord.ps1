function ConvertTo-PurviewPrinterRecord {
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
            throw 'A printer entry cannot be null.'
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
            throw 'Each printer entry must include Alias.'
        }

        $output = [ordered]@{
            alias = $alias
        }

        $mappedProperties = @(
            @{ OutputName = 'name'; Candidates = @('FriendlyPrinterName', 'Name', 'name'); ValueType = 'string' },
            @{ OutputName = 'usbPrinter'; Candidates = @('UsbPrinter', 'usbPrinter'); ValueType = 'boolString' },
            @{ OutputName = 'usbProductId'; Candidates = @('UsbProductId', 'usbProductId'); ValueType = 'string' },
            @{ OutputName = 'usbVendorId'; Candidates = @('UsbVendorId', 'usbVendorId'); ValueType = 'string' },
            @{ OutputName = 'from'; Candidates = @('From', 'from'); ValueType = 'string' },
            @{ OutputName = 'to'; Candidates = @('To', 'to'); ValueType = 'string' },
            @{ OutputName = 'printToFile'; Candidates = @('PrintToFile', 'printToFile'); ValueType = 'boolString' },
            @{ OutputName = 'universalPrintDeployedOnPrinter'; Candidates = @('UniversalPrintDeployedOnPrinter', 'universalPrintDeployedOnPrinter'); ValueType = 'boolString' },
            @{ OutputName = 'corporatePrinter'; Candidates = @('CorporatePrinter', 'corporatePrinter'); ValueType = 'boolString' },
            @{ OutputName = 'nonUsbLocalPrinter'; Candidates = @('NonUsbLocalPrinter', 'nonUsbLocalPrinter'); ValueType = 'boolString' }
        )

        foreach ($mapping in $mappedProperties) {
            foreach ($candidateName in $mapping.Candidates) {
                if (-not $propertyBag.ContainsKey($candidateName)) {
                    continue
                }

                $candidateValue = $propertyBag[$candidateName]
                if ($null -eq $candidateValue) {
                    continue
                }

                if ($mapping.ValueType -eq 'boolString') {
                    if ($candidateValue -is [bool]) {
                        $output[$mapping.OutputName] = ([string]$candidateValue).ToLowerInvariant()
                        break
                    }

                    if (-not [string]::IsNullOrWhiteSpace([string]$candidateValue)) {
                        $output[$mapping.OutputName] = ([string]$candidateValue).ToLowerInvariant()
                        break
                    }
                }
                elseif (-not [string]::IsNullOrWhiteSpace([string]$candidateValue)) {
                    $output[$mapping.OutputName] = [string]$candidateValue
                    break
                }
            }
        }

        foreach ($property in @($resolvedObject.PSObject.Properties)) {
            if ($output.Contains($property.Name)) {
                continue
            }

            if ($property.Name -cmatch '^(alias|name|usbPrinter|usbProductId|usbVendorId|from|to|printToFile|universalPrintDeployedOnPrinter|corporatePrinter|nonUsbLocalPrinter)$') {
                if ($property.Value -is [bool]) {
                    $output[$property.Name] = ([string]$property.Value).ToLowerInvariant()
                }
                else {
                    $output[$property.Name] = $property.Value
                }
            }
        }

        if (-not $output.Contains('usbPrinter')) {
            if ($output.Contains('usbProductId') -or $output.Contains('usbVendorId')) {
                $output['usbPrinter'] = 'true'
            }
            else {
                $output['usbPrinter'] = 'false'
            }
        }

        $identifierKeys = @($output.Keys | Where-Object { $_ -notin @('alias', 'usbPrinter') })
        if ($identifierKeys.Count -eq 0) {
            throw "Printer entry '$alias' must include at least one identifier such as FriendlyPrinterName, UsbProductId, UsbVendorId, or a supported printer flag."
        }

        return $output
    }
}
