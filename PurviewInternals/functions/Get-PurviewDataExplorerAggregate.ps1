function Get-PurviewDataExplorerAggregate {
    <#
    .SYNOPSIS
    Reads Data Explorer counts for one classification type in the active tenant.

    .DESCRIPTION
    Returns one result with ClassificationType, Records and SnapshotTimestamps.
    Each record contains ClassificationId and Count. Each snapshot contains
    CloudName and the original UTC Timestamp string. An empty array means the
    service returned no entries for that field.

    .PARAMETER ClassificationType
    The native type to request: Sensitivity, SensitiveInformationType,
    TrainableClassifier or Retention.

    .PARAMETER IncludeWorkloadCounts
    Adds WorkloadCounts to each record from the same response. Unknown workloads,
    invalid counts or totals that disagree with Count fail the entire read.

    .EXAMPLE
    Get-PurviewDataExplorerAggregate -ClassificationType Sensitivity
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Sensitivity', 'SensitiveInformationType', 'TrainableClassifier', 'Retention', IgnoreCase = $false)]
        [ValidatePattern('\A[A-Za-z]+\z', Options = [System.Text.RegularExpressions.RegexOptions]::None,
            ErrorMessage = 'Specify a Data Explorer classification type using its native spelling.')]
        [string]$ClassificationType,

        [switch]$IncludeWorkloadCounts
    )

    $ErrorActionPreference = 'Stop'
    $previousError = if ($global:Error.Count -gt 0) { $global:Error[0] }
    try {
        $guard = Get-PurviewComplianceConnectionGuard -TrackActiveTenant
        $tenantId = [guid]::Empty
        if (-not $script:purviewPortalSession -or
            -not [guid]::TryParseExact($guard.ConnectionTenantId, 'D', [ref]$tenantId) -or $tenantId -eq [guid]::Empty) {
            throw 'Missing active portal session or tenant.'
        }

        $route = Get-PurviewRegisteredRoute -Name 'GetDataExplorerTypeAggregates'
        if ($route.stable -ne $true -or
            -not [string]::Equals($route.surface, 'Proxy', [StringComparison]::Ordinal) -or
            -not [string]::Equals($route.method, 'POST', [StringComparison]::Ordinal) -or
            -not [string]::Equals($route.path, '/purviewplatform/api/v1/insight/GetTypeAggregatesV2', [StringComparison]::Ordinal)) {
            throw 'Unexpected Data Explorer aggregate route.'
        }

        Assert-PurviewConnectionNotDisconnected @guard
        $headers = Get-PurviewPageHeader -Page ContentExplorer -TenantId $tenantId.ToString()
        Assert-PurviewConnectionNotDisconnected @guard
        $response = Invoke-PurviewPageRequest -ContentExplorer -Method $route.method -Path "/apiproxy$($route.path)" `
            -Headers $headers -Body @{ type = $ClassificationType } `
            -PreserveJsonArray -PreserveJsonDateStrings -RequireHttp200 -ValidateJsonMemberNames
        Assert-PurviewConnectionNotDisconnected @guard -AfterDispatch

        [string[]]$names = @($response.PSObject.Properties.Name)
        if ($response.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject] -or $names.Count -ne 3 -or
            [array]::IndexOf($names, 'AggregateType') -lt 0 -or [array]::IndexOf($names, 'Records') -lt 0 -or
            [array]::IndexOf($names, 'SnapshotTimeStamps') -lt 0 -or $response.AggregateType -isnot [string] -or
            -not [string]::Equals($response.AggregateType, $ClassificationType, [StringComparison]::Ordinal) -or
            $response.Records -isnot [array] -or $response.SnapshotTimeStamps -isnot [array]) {
            throw 'Invalid Data Explorer aggregate envelope.'
        }

        if ($IncludeWorkloadCounts) {
            $workloads = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
            $workloads['M365;EXO'] = 'Exchange'
            $workloads['M365;ODB'] = 'OneDrive'
            $workloads['M365;SPO'] = 'SharePoint'
            $workloads['M365;Teams'] = 'Teams'
            $workloads['M365;Copilot'] = 'Copilot'
        }
        $seenIds = [Collections.Generic.HashSet[guid]]::new()
        $records = @(foreach ($row in $response.Records) {
            $names = @($row.PSObject.Properties.Name)
            $id = [guid]::Empty
            if ($row.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject] -or
                [array]::IndexOf($names, 'Id') -lt 0 -or [array]::IndexOf($names, 'Count') -lt 0 -or
                $row.Id -isnot [string] -or $row.Id.Length -ne 36 -or
                -not [guid]::TryParseExact($row.Id, 'D', [ref]$id) -or $id -eq [guid]::Empty -or
                ($row.Count -isnot [int] -and $row.Count -isnot [long] -and $row.Count -isnot [System.Numerics.BigInteger]) -or
                $row.Count -lt 0 -or -not $seenIds.Add($id)) {
                throw 'Invalid or duplicate Data Explorer classification record.'
            }
            $record = [ordered]@{ ClassificationId = $row.Id; Count = $row.Count }
            if ($IncludeWorkloadCounts) {
                if ([array]::IndexOf($names, 'WorkloadCount') -lt 0 -or
                    $row.WorkloadCount.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject]) {
                    throw 'Invalid Data Explorer workload map.'
                }

                $sum = [bigint]0
                $record.WorkloadCounts = @(foreach ($entry in $row.WorkloadCount.PSObject.Properties) {
                    $count = $entry.Value
                    if (-not $workloads.ContainsKey($entry.Name) -or
                        ($count -isnot [int] -and $count -isnot [long] -and $count -isnot [bigint]) -or $count -lt 0) {
                        throw 'Invalid Data Explorer workload count.'
                    }
                    $sum += $count
                    [pscustomobject]@{ Workload = $workloads[$entry.Name]; Count = $count }
                })
                if ($sum -ne $row.Count) { throw 'Inconsistent Data Explorer workload total.' }
            }
            [pscustomobject]$record
        })

        $seenSnapshots = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $snapshots = @(foreach ($snapshot in $response.SnapshotTimeStamps) {
            $names = @($snapshot.PSObject.Properties.Name)
            $timestamp = [datetime]::MinValue
            if ($snapshot.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject] -or $names.Count -ne 2 -or
                [array]::IndexOf($names, 'CloudName') -lt 0 -or [array]::IndexOf($names, 'Timestamp') -lt 0 -or
                $snapshot.CloudName -isnot [string] -or [string]::IsNullOrWhiteSpace($snapshot.CloudName) -or
                $snapshot.CloudName -match '\p{Cc}' -or $snapshot.Timestamp -isnot [string] -or
                $snapshot.Timestamp -cnotmatch '\A[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]{1,7})?Z\z' -or
                -not [datetime]::TryParseExact($snapshot.Timestamp, "yyyy-MM-dd'T'HH:mm:ss.FFFFFFF'Z'",
                    [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$timestamp) -or
                -not $seenSnapshots.Add("$($snapshot.CloudName)`0$($timestamp.Ticks)")) {
                throw 'Invalid or duplicate Data Explorer snapshot.'
            }
            [pscustomobject]@{ CloudName = $snapshot.CloudName; Timestamp = $snapshot.Timestamp }
        })
        Assert-PurviewConnectionNotDisconnected @guard -AfterDispatch
    }
    catch {
        Clear-PurviewAuthErrorHistory -Previous $previousError
        throw 'Unable to read a complete Data Explorer classification aggregate. Check the active Purview connection and retry.'
    }

    [pscustomobject]@{
        ClassificationType = $ClassificationType
        Records = $records
        SnapshotTimestamps = $snapshots
    }
}
