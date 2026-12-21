function Get-PurviewEndpointDlpMachineStatusHistory {
    <#
    .SYNOPSIS
    Gets aggregate Endpoint DLP machine counts over time.

    .DESCRIPTION
    Returns one object per time bucket in service order, with the original
    TimeLabel string and integer TotalCount. An empty array produces no output.

    .PARAMETER LookingBackInDays
    The requested lookback window in days. Omitted from the request by default.
    Live behavior with the lookback omitted remains unverified.

    .PARAMETER LastPolicyUpdateTime
    The policy-update cutoff as a date and time. Supply this parameter explicitly
    for every request. Omitting it terminates the command before transport without
    prompting. Include an explicit offset when supplying a string.

    .PARAMETER TenantId
    The tenant selector. Defaults to the connected tenant.

    .EXAMPLE
    Get-PurviewEndpointDlpMachineStatusHistory -LookingBackInDays 7 -LastPolicyUpdateTime '2026-10-29T00:00:00Z'
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [int]$LookingBackInDays,

        [datetimeoffset]$LastPolicyUpdateTime,

        [string]$TenantId
    )

    if (-not $PSBoundParameters.ContainsKey('LastPolicyUpdateTime')) {
        $PSCmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new(
            [System.ArgumentException]::new('Specify -LastPolicyUpdateTime to request Endpoint DLP machine status history.'),
            'PurviewEndpointDlpMachineStatusHistoryMissingCutoff', 'InvalidArgument', $null
        ))
    }

    $route = Get-PurviewRegisteredRoute -Name 'GetPurviewEndpointDlpMachineStatusHistory'
    $path = [string]$route.path
    $culture = [System.Globalization.CultureInfo]::InvariantCulture
    $query = @(
        if ($PSBoundParameters.ContainsKey('LookingBackInDays')) {
            'lookingBackInDays=' + $LookingBackInDays.ToString($culture)
        }
        'lastPolicyUpdateTime=' + [uri]::EscapeDataString($LastPolicyUpdateTime.ToString('o', $culture))
    )
    $path += '?' + ($query -join '&')

    $headers = Get-PurviewPageHeader -Page 'DeviceHealth' -TenantId $TenantId
    $response = Invoke-PurviewProxyRequest -Path $path -Method ([string]$route.method) -Headers $headers -TenantId $TenantId -PreserveJsonArray -PreserveJsonDateStrings
    if ($response -isnot [array]) {
        throw [System.IO.InvalidDataException]::new('Purview Endpoint DLP machine status history returned an unexpected response shape.')
    }

    $buckets = foreach ($bucket in $response) {
        [string[]]$propertyNames = @(
            if ($bucket -is [pscustomobject]) {
                $bucket.PSObject.Properties.Name
            }
        )
        # String equality in Array.IndexOf is ordinal. PowerShell member lookup is case-insensitive.
        if ([array]::IndexOf($propertyNames, 'TimeLabel') -lt 0 -or
            [array]::IndexOf($propertyNames, 'TotalCount') -lt 0 -or
            $bucket.TimeLabel -isnot [string] -or
            ($bucket.TotalCount -isnot [long] -and $bucket.TotalCount -isnot [System.Numerics.BigInteger])) {
            throw [System.IO.InvalidDataException]::new('Purview Endpoint DLP machine status history returned an invalid time bucket.')
        }

        [pscustomobject]@{
            TimeLabel  = $bucket.TimeLabel
            TotalCount = $bucket.TotalCount
        }
    }

    return $buckets
}
