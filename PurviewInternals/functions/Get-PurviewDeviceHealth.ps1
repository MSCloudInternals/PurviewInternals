function Get-PurviewDeviceHealth {
    <#
    .SYNOPSIS
    Gets device health counts for the standard Purview report windows.

    .DESCRIPTION
    Returns the count for each window and its original response. If a response
    lacks a valid count, the command stops and identifies the affected window.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $headers = Get-PurviewDeviceHealthPageHeader -TenantId $TenantId
    $routes = [ordered]@{
        UpdatedLast1Day = 'GetPurviewDeviceUpdatedCountLast1Day'
        Last1Day        = 'GetPurviewDeviceCountLast1Day'
        Last3Day        = 'GetPurviewDeviceCountLast3Day'
        Last7Day        = 'GetPurviewDeviceCountLast7Day'
        Last30Day       = 'GetPurviewDeviceCountLast30Day'
    }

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

        $count = 0
        if (($countValue -isnot [string] -and $countValue -isnot [ValueType]) -or
            -not [int]::TryParse([string]$countValue, [ref]$count) -or $count -lt 0) {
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
