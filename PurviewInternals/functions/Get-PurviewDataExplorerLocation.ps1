function Get-PurviewDataExplorerLocation {
    <#
    .SYNOPSIS
    Reads SharePoint site counts for one populated Data Explorer classification.

    .DESCRIPTION
    Returns one validated root summary with site URLs and counts. Requires
    visible SharePoint counts. Does not follow cursors or open sites or files.

    .PARAMETER ClassificationType
    Sensitivity, SensitiveInformationType or TrainableClassifier, using native spelling.

    .PARAMETER ClassificationId
    A nonempty classification GUID from Get-PurviewDataExplorerAggregate.

    .PARAMETER IncludeAggregateSnapshots
    Includes cloud names and UTC timestamps from the classification aggregate.
    These timestamps do not establish when SharePoint location counts were measured.

    .EXAMPLE
    Get-PurviewDataExplorerLocation -ClassificationType Sensitivity -ClassificationId $labelId
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Sensitivity', 'SensitiveInformationType', 'TrainableClassifier', IgnoreCase = $false)]
        [ValidatePattern('\A[A-Za-z]+\z', Options = [Text.RegularExpressions.RegexOptions]::None)]
        [string]$ClassificationType,

        [Parameter(Mandatory)]
        [guid]$ClassificationId,

        [switch]$IncludeAggregateSnapshots
    )

    $ErrorActionPreference = 'Stop'
    $previousError = if ($global:Error.Count -gt 0) { $global:Error[0] }
    try {
        $guard = Get-PurviewComplianceConnectionGuard -TrackActiveTenant
        $session = $script:purviewPortalSession
        if (-not $session -or $ClassificationId -eq [guid]::Empty) { throw 'Missing session or classification.' }
        $checkConnection = {
            Assert-PurviewConnectionNotDisconnected @guard -AfterDispatch
            if (-not [object]::ReferenceEquals($session, $script:purviewPortalSession)) { throw 'Session changed.' }
        }

        $route = Get-PurviewRegisteredRoute -Name GetDataExplorerSharePointLocations
        if ($route.stable -ne $true -or
            -not [string]::Equals($route.surface, 'Proxy', [StringComparison]::Ordinal) -or
            -not [string]::Equals($route.method, 'GET', [StringComparison]::Ordinal) -or
            -not [string]::Equals($route.path, '/purviewplatform/api/v1/insight/GetTypePathAggregatesItems?type={Type}&id={Id}&name={Name}&source=SPO&group=M365&pagingContext=&searchString=&filter=', [StringComparison]::Ordinal)) {
            throw 'Unexpected location route.'
        }

        & $checkConnection
        $aggregate = Get-PurviewDataExplorerAggregate -ClassificationType $ClassificationType -IncludeWorkloadCounts
        & $checkConnection
        $records = @($aggregate.Records | Where-Object { [guid]$_.ClassificationId -eq $ClassificationId })
        if ($records.Count -ne 1) { throw 'Classification unavailable.' }
        $source = @($records[0].WorkloadCounts | Where-Object Workload -EQ SharePoint)
        if ($source.Count -ne 1 -or $source[0].Count -le 0) { throw 'No populated SharePoint source.' }

        # Resolve the native name from the same tenant, never from caller-supplied query text.
        # Use the registered default GetTypesV2 filter with strict lookup semantics.
        $homeHeaders = Get-PurviewPageHeader -Page Home -TenantId $guard.ConnectionTenantId
        & $checkConnection
        $definitions = Invoke-PurviewRegisteredRoute -Name GetPurviewClassificationType -Headers $homeHeaders `
            -PreserveJsonArray -PreserveJsonDateStrings -JsonAsHashtable -RequireHttp200 -ValidateJsonMemberNames
        & $checkConnection
        if ($definitions -isnot [array]) { throw 'Invalid classification definitions.' }
        foreach ($definition in $definitions) {
            if ($definition -isnot [Collections.IDictionary]) { throw 'Invalid classification definition.' }
        }
        $types = @($definitions | Where-Object {
            $_['Type'] -is [string] -and [string]::Equals($_['Type'], $ClassificationType, [StringComparison]::Ordinal)
        })
        if ($types.Count -ne 1 -or $types[0]['TagRecords'] -isnot [array]) { throw 'Missing classification type.' }
        $id = $records[0].ClassificationId
        $tags = @($types[0]['TagRecords'] | Where-Object {
            $_ -is [Collections.IDictionary] -and $_['Id'] -is [string] -and
                [string]::Equals($_['Id'], $id, [StringComparison]::OrdinalIgnoreCase)
        })
        if ($tags.Count -ne 1) { throw 'Ambiguous classification.' }
        $name = $tags[0]['Name']
        if ($name -isnot [string] -or [string]::IsNullOrWhiteSpace($name) -or $name -match '\p{Cc}') {
            throw 'Invalid classification name.'
        }

        $path = Expand-PurviewRoutePath -Route $route -Name $route.name -PlaceholderValues @{
            Type = $ClassificationType
            Id = $id
            Name = [uri]::EscapeDataString($name)
        }
        $headers = Get-PurviewPageHeader -Page ContentExplorer -TenantId $guard.ConnectionTenantId
        & $checkConnection
        $root = Invoke-PurviewPageRequest -ContentExplorer -Method $route.method -Path "/apiproxy$path" `
            -Headers $headers -PreserveJsonArray -PreserveJsonDateStrings -RequireHttp200 -ValidateJsonMemberNames
        & $checkConnection

        $assertFields = {
            param($Row, [string[]]$Fields)
            if ($Row.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject]) { throw 'Invalid object.' }
            [string[]]$names = @($Row.PSObject.Properties.Name)
            foreach ($field in $Fields) {
                if ([array]::IndexOf($names, $field) -lt 0) { throw 'Missing field.' }
            }
        }
        & $assertFields $root @('MorePagesAvailable', 'PagingContext', 'FileItems', 'FolderItems', 'TagAggregates')
        if ($root.MorePagesAvailable -isnot [bool] -or $root.MorePagesAvailable -or $null -ne $root.PagingContext -or
            $root.FileItems -isnot [array] -or $root.FileItems.Length -ne 0 -or
            $root.FolderItems -isnot [array] -or $root.TagAggregates -isnot [array]) {
            throw 'Incomplete location response.'
        }

        # The root ID is unrelated to the selected tag. Other tags can share these locations.
        $matchesFound = 0
        foreach ($tag in $root.TagAggregates) {
            & $assertFields $tag @('Id', 'Count')
            if ($tag.Id -isnot [string]) { throw 'Invalid tag.' }
            if ([string]::Equals($tag.Id, $id, [StringComparison]::OrdinalIgnoreCase)) {
                $matchesFound++
                if (($tag.Count -isnot [int] -and $tag.Count -isnot [long] -and $tag.Count -isnot [bigint]) -or
                    $tag.Count -ne $source[0].Count) { throw 'Inconsistent tag count.' }
            }
        }
        if ($matchesFound -ne 1) { throw 'Missing or duplicate tag.' }

        $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $total = [bigint]0
        $locations = @(foreach ($row in $root.FolderItems) {
            & $assertFields $row @('Name', 'Count')
            $url = $null
            if ($row.Name -isnot [string] -or $row.Name -match '[\\?#\s\p{Cc}]' -or
                -not [uri]::TryCreate($row.Name, [UriKind]::Absolute, [ref]$url) -or
                -not $url.IsWellFormedOriginalString() -or $url.Scheme -ne 'https' -or $url.UserInfo -or
                -not $seen.Add($url.AbsoluteUri.TrimEnd('/')) -or
                ($row.Count -isnot [int] -and $row.Count -isnot [long] -and $row.Count -isnot [bigint]) -or $row.Count -lt 0) {
                throw 'Invalid location.'
            }
            $total += $row.Count
            [pscustomobject]@{ Location = $row.Name; Count = $row.Count }
        })
        if ($total -ne $source[0].Count) { throw 'Inconsistent location total.' }
        & $checkConnection
    }
    catch {
        Clear-PurviewAuthErrorHistory -Previous $previousError
        throw 'Unable to verify Data Explorer SharePoint locations. Check the classification, access and active connection.'
    }

    $result = [ordered]@{
        ClassificationType = $ClassificationType
        ClassificationId = $id
        Workload = 'SharePoint'
        Count = $source[0].Count
        Locations = $locations
    }
    if ($IncludeAggregateSnapshots) { $result.AggregateSnapshots = $aggregate.SnapshotTimestamps }
    [pscustomobject]$result
}
