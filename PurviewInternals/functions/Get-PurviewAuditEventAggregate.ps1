function Get-PurviewAuditEventAggregate {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [ValidateSet('Operation', 'Workload', 'User')]
        [string]$By = 'Operation',

        [ValidateRange(1, 500)]
        [int]$Top = 10,

        [string]$TenantId,

        [switch]$All
    )

    $searchResult = Get-PurviewAuditSearchResult -TenantId $TenantId -All:$All
    $records = if ($searchResult.PSObject.Properties['Records']) { @($searchResult.Records) } else { @() }

    $projectedRecords = foreach ($record in $records) {
        $value = '[Unknown]'
        switch ($By) {
            'Operation' {
                if ($record.PSObject.Properties['Operation'] -and -not [string]::IsNullOrWhiteSpace([string]$record.Operation)) {
                    $value = [string]$record.Operation
                }
            }
            'Workload' {
                if ($record.PSObject.Properties['Workload'] -and -not [string]::IsNullOrWhiteSpace([string]$record.Workload)) {
                    $value = [string]$record.Workload
                }
            }
            'User' {
                if ($record.PSObject.Properties['UserId'] -and -not [string]::IsNullOrWhiteSpace([string]$record.UserId)) {
                    $value = [string]$record.UserId
                } elseif ($record.PSObject.Properties['UserKey'] -and -not [string]::IsNullOrWhiteSpace([string]$record.UserKey)) {
                    $value = [string]$record.UserKey
                } elseif ($record.PSObject.Properties['Actor'] -and -not [string]::IsNullOrWhiteSpace([string]$record.Actor)) {
                    $value = [string]$record.Actor
                }
            }
        }

        [pscustomobject]@{
            AggregateValue = $value
            Record         = $record
        }
    }

    $grouped = @(
        $projectedRecords | Group-Object -Property AggregateValue | Sort-Object -Property @(
            @{ Expression = 'Count'; Descending = $true },
            @{ Expression = 'Name'; Descending = $false }
        ) | Select-Object -First $Top
    )

    return @(
        $grouped | ForEach-Object {
            [pscustomobject][ordered]@{
                GroupBy    = $By
                Value      = [string]$_.Name
                Count      = [int]$_.Count
                Percentage = if ($searchResult.RecordCount -gt 0) { [math]::Round(($_.Count / $searchResult.RecordCount) * 100, 2) } else { 0 }
                Raw        = @($_.Group | ForEach-Object { $_.Record })
            }
        }
    )
}
