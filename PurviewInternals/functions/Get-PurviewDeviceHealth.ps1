function Get-PurviewDeviceHealth {
    <#
    .SYNOPSIS
    Gets device health counts for the standard Purview report windows.

    .DESCRIPTION
    Returns the count for each window and its original response. If a response
    lacks a valid count, the command stops and identifies the affected window.

    .EXAMPLE
    Get-PurviewDeviceHealth

    Compares device health counts across the standard reporting windows.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'DeviceHealth' -TenantId $TenantId
    $routes = [ordered]@{
        UpdatedLast1Day = 'GetPurviewDeviceUpdatedCountLast1Day'
        Last1Day        = 'GetPurviewDeviceCountLast1Day'
        Last3Day        = 'GetPurviewDeviceCountLast3Day'
        Last7Day        = 'GetPurviewDeviceCountLast7Day'
        Last30Day       = 'GetPurviewDeviceCountLast30Day'
    }

    $numericTypes = @('SByte', 'Byte', 'Int16', 'UInt16', 'Int32', 'UInt32', 'Int64', 'UInt64', 'Single', 'Double', 'Decimal')
    $counts = [ordered]@{}
    $raw = [ordered]@{}
    foreach ($window in $routes.Keys) {
        $response = Invoke-PurviewRegisteredRoute -Name $routes[$window] -Headers $headers -TenantId $TenantId
        $countValue = $null
        if ($null -ne $response) {
            # JSON object fields are note properties. PowerShell also exposes a synthetic Count on scalars.
            $countProperty = $response.PSObject.Properties['Count']
            if ($countProperty -is [System.Management.Automation.PSNoteProperty]) {
                $countValue = $countProperty.Value
            }
        }

        $count = ConvertFrom-PurviewIntegerValue $countValue
        if ($null -eq $count -and $null -ne $countValue -and [Type]::GetTypeCode($countValue.GetType()) -in $numericTypes) {
            # The report also accepts exact whole numbers such as JSON 3.0. Check before narrowing.
            $number = if ($countValue -is [decimal]) { $countValue } else { [double]$countValue }
            $whole = if ($number -is [decimal]) { [decimal]::Truncate($number) } else { [math]::Truncate($number) }
            if ([double]::IsFinite([double]$number) -and $number -ge 0 -and
                $number -le [int]::MaxValue -and $number -eq $whole) {
                $count = ConvertFrom-PurviewIntegerValue ([long]$number)
            }
        }

        if ($null -eq $count -or $count -lt 0) {
            $ErrorActionPreference = 'Stop'
            throw [System.Management.Automation.ErrorRecord]::new(
                [System.IO.InvalidDataException]::new("Purview device health returned an invalid count for '$window'. Re-run Get-PurviewDeviceHealth to refresh the report."),
                'PurviewDeviceHealthInvalidCount', 'InvalidData', $null
            )
        }

        $counts["${window}Count"] = $count
        $raw[$window] = $response
    }

    $counts.Raw = [pscustomobject]$raw
    return [pscustomobject]$counts
}
