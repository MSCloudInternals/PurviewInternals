function Get-PurviewEndpointDlpPrinterGroup {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [string]$Name,

        [string]$Id,

        [string]$TenantId
    )

    $headers = Get-PurviewEndpointDlpPageHeader -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers

    $convertBooleanValue = {
        param(
            [object]$Value
        )

        if ($null -eq $Value -or [string]::IsNullOrWhiteSpace([string]$Value)) {
            return $null
        }

        if ($Value -is [bool]) {
            return $Value
        }

        if ([string]$Value -match '^(true|false)$') {
            return [bool]::Parse([string]$Value)
        }

        return [string]$Value
    }

    $output = foreach ($group in @($state.PrinterGroups)) {
        $printers = foreach ($printer in @($group.printers)) {
            [pscustomobject][ordered]@{
                Alias                           = [string]$printer.alias
                FriendlyPrinterName             = if ($printer.PSObject.Properties.Name -contains 'name') { [string]$printer.name } else { $null }
                UsbPrinter                      = & $convertBooleanValue $printer.usbPrinter
                UsbProductId                    = if ($printer.PSObject.Properties.Name -contains 'usbProductId') { [string]$printer.usbProductId } else { $null }
                UsbVendorId                     = if ($printer.PSObject.Properties.Name -contains 'usbVendorId') { [string]$printer.usbVendorId } else { $null }
                From                            = if ($printer.PSObject.Properties.Name -contains 'from') { [string]$printer.from } else { $null }
                To                              = if ($printer.PSObject.Properties.Name -contains 'to') { [string]$printer.to } else { $null }
                PrintToFile                     = & $convertBooleanValue $printer.printToFile
                UniversalPrintDeployedOnPrinter = & $convertBooleanValue $printer.universalPrintDeployedOnPrinter
                CorporatePrinter                = & $convertBooleanValue $printer.corporatePrinter
                NonUsbLocalPrinter              = & $convertBooleanValue $printer.nonUsbLocalPrinter
                Raw                             = $printer
            }
        }

        [pscustomobject][ordered]@{
            Name         = [string]$group.groupName
            Id           = if ($group.PSObject.Properties.Name -contains 'groupId') { [string]$group.groupId } else { $null }
            PrinterCount = @($printers).Count
            Printers     = @($printers)
            Raw          = $group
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
