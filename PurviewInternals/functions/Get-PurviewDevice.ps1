function Get-PurviewDevice {
    <#
    .SYNOPSIS
    Gets device inventory from one or more Purview pages.

    .PARAMETER PageIndex
    The starting page index. The default is 1, matching the first request observed in the Purview Devices view. The cmdlet also accepts an explicit index of 0.

    .PARAMETER PageSize
    The requested number of devices per page, before local filtering. The default is 50.

    .PARAMETER MaxPages
    The maximum number of pages to request, starting at PageIndex. The default is 1. An empty or repeated page ends the scan early. Repeats are detected by machine IDs when all rows have them, or by full rows when an ID is missing.

    .EXAMPLE
    Get-PurviewDevice -ActiveOnly -MaxPages 5
    Applies the filter across up to five pages, starting at index 1.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$UserPrincipalName,

        [string[]]$OsPlatform,

        [string[]]$HealthStatus,

        [string[]]$ConfigurationStatus,

        [string[]]$PolicyStatus,

        [int]$LookingBackInDays = 30,

        [ValidateRange(1, 2147483647)]
        [int]$PageSize = 50,

        [ValidateRange(0, 2147483647)]
        [int]$PageIndex = 1,

        [switch]$ActiveOnly,

        [switch]$DlpEnabledOnly,

        [string]$TenantId,

        [ValidateRange(1, 2147483647)]
        [int]$MaxPages = 1
    )

    if ([long]$PageIndex + $MaxPages - 1 -gt [int]::MaxValue) {
        throw 'The requested device page range exceeds the maximum page index.'
    }

    $route = Get-PurviewRegisteredRoute -Name 'GetPurviewDevice'
    $headers = Get-PurviewPageHeader -Page 'Device' -TenantId $TenantId
    function ConvertTo-OrderedDeviceValue ($Value) {
        if ($Value -is [pscustomobject]) {
            $properties = $Value.PSObject.Properties
            [string[]]$names = @(foreach ($property in $properties) { $property.Name })
            [array]::Sort($names, [System.StringComparer]::Ordinal)
            $ordered = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::Ordinal)
            foreach ($name in $names) {
                $ordered[$name] = ConvertTo-OrderedDeviceValue $properties[$name].Value
            }
            return $ordered
        }

        if ($Value -is [array]) {
            return ,@(foreach ($item in $Value) {
                ,(ConvertTo-OrderedDeviceValue $item)
            })
        }

        return $Value
    }

    $seenIncompletePages = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $seenPages = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $devices = for ($offset = 0; $offset -lt $MaxPages; $offset++) {
        $index = $PageIndex + $offset
        $query = 'lookingBackInDays={0}&pageSize={1}&pageIndex={2}' -f $LookingBackInDays, $PageSize, $index
        $jsonContent = $null
        $response = Invoke-PurviewProxyRequest -Path ('{0}?{1}' -f ([string]$route.path), $query) -Method ([string]$route.method) -Headers $headers -TenantId $TenantId -PreserveJsonArray -ParsedJsonContent ([ref]$jsonContent)
        $invalidPage = [System.Management.Automation.ErrorRecord]::new(
            [System.IO.InvalidDataException]::new("Purview device inventory returned an unrecognized response on page $index."),
            'PurviewDeviceResponseInvalid', 'InvalidData', $null)
        if (Test-PurviewComplianceAdminError -Response $response) { throw $invalidPage }
        $page = $response
        if ($null -ne $response -and $response.PSObject.Properties['value']) {
            if ($response.value -isnot [array] -or $null -ne $response.error) {
                throw $invalidPage
            }
            $page = $response.value
        }
        if ($null -eq $page) {
            break
        }

        $page = @($page)
        if ($page.Count -eq 0) {
            break
        }

        foreach ($device in $page) {
            if ($null -eq $device -or (-not $device.PSObject.Properties['ComputerDnsName'] -and -not $device.PSObject.Properties['SenseMachineId'])) {
                throw $invalidPage
            }
        }

        if ($MaxPages -gt 1) {
            $machineIds = @($page.SenseMachineId | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Sort-Object)
            if ($machineIds.Count -eq $page.Count) {
                $pageKey = ConvertTo-Json -InputObject $machineIds -Compress
                $isNewPage = $seenPages.Add($pageKey)
            }
            else {
                $comparisonPage = $page
                if ($null -ne $jsonContent) {
                    # Compare wire timestamp strings while keeping the usual parsed values in the output.
                    $comparisonPage = ConvertFrom-Json -InputObject $jsonContent -Depth 50 -NoEnumerate -DateKind String
                    if ($response.PSObject.Properties['value']) {
                        $comparisonPage = $comparisonPage.value
                    }
                }
                [string[]]$rows = foreach ($device in $comparisonPage) {
                    ConvertTo-Json -InputObject (ConvertTo-OrderedDeviceValue $device) -Depth 100 -Compress
                }
                [array]::Sort($rows, [System.StringComparer]::Ordinal)
                # Compact JSON rows escape literal newlines, so the separator preserves row boundaries.
                $pageBytes = [System.Text.Encoding]::UTF8.GetBytes($rows -join "`n")
                $pageDigest = [System.Security.Cryptography.SHA256]::HashData($pageBytes)
                $isNewPage = $seenIncompletePages.Add([Convert]::ToHexString($pageDigest))
            }

            if (-not $isNewPage) {
                Write-Warning "Purview device inventory repeated a page at index $index. Results may be incomplete."
                break
            }
        }

        $page
    }

    $output = foreach ($device in $devices) {
        [pscustomobject][ordered]@{
            Name                                = $device.ComputerDnsName
            UserPrincipalName                   = $device.DlpUpn
            OsPlatform                          = $device.OsPlatform
            OsVersion                           = $device.OsVersion
            HealthStatus                        = $device.HealthStatus
            LastSeen                            = ConvertFrom-PurviewDateTimeValue $device.LastSeen
            SenseMachineId                      = $device.SenseMachineId
            ConfigurationStatus                 = $device.ConfigurationStatus
            PolicyStatus                        = $device.PolicyStatus
            DlpPolicyLastModifiedTimeUtc        = ConvertFrom-PurviewDateTimeValue $device.DlpPolicyLastModifiedTimeUTC
            IsDlpEnabled                        = ConvertFrom-PurviewBooleanValue $device.IsDlpEnabled
            HasValidUpn                         = ConvertFrom-PurviewBooleanValue $device.HasDlpValidUpn
            HasAccessibilityAccessApproved      = ConvertFrom-PurviewBooleanValue $device.IsDlpAccessibilityAccessApproved
            HasFullDiskAccessApproved           = ConvertFrom-PurviewBooleanValue $device.IsDlpFullDiskAccessApproved
            IsEndpointSecurityClientCreated     = ConvertFrom-PurviewBooleanValue $device.IsDlpEndpointSecurityClientCreated
            IsNetworkAgentStarted               = ConvertFrom-PurviewBooleanValue $device.IsDlpNetworkAgentStarted
            IsDefenderRealTimeProtectionEnabled = ConvertFrom-PurviewBooleanValue $device.IsDefenderRealTimeProtectionEnabled
            IsDefenderBehaviorMonitoringEnabled = ConvertFrom-PurviewBooleanValue $device.IsDefenderBehaviorMonitoringEnabled
            DefenderEngineVersion               = $device.DefenderEngineVersion
            DefenderPackageVersionForMac        = $device.DefenderPackageVersionForMac
            DefenderVersionStatus               = $device.DefenderVersionStatus
            OsProcessor                         = $device.OsProcessor
            OsBuild                             = $device.OsBuild
            OsRevision                          = $device.OsRevision
            LastIpAddress                       = $device.LastIpAddress
            FirstTimeOnboardedUtc               = ConvertFrom-PurviewDateTimeValue $device.FirstTimeOnboardedUTC
            Raw                                 = $device
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.Name -like $Name })
    }

    if (-not [string]::IsNullOrWhiteSpace($UserPrincipalName)) {
        $output = @($output | Where-Object { $_.UserPrincipalName -like $UserPrincipalName })
    }

    if ($PSBoundParameters.ContainsKey('OsPlatform') -and $OsPlatform.Count -gt 0) {
        $output = @($output | Where-Object { $_.OsPlatform -in $OsPlatform })
    }

    if ($PSBoundParameters.ContainsKey('HealthStatus') -and $HealthStatus.Count -gt 0) {
        $output = @($output | Where-Object { $_.HealthStatus -in $HealthStatus })
    }

    if ($PSBoundParameters.ContainsKey('ConfigurationStatus') -and $ConfigurationStatus.Count -gt 0) {
        $output = @($output | Where-Object { $_.ConfigurationStatus -in $ConfigurationStatus })
    }

    if ($PSBoundParameters.ContainsKey('PolicyStatus') -and $PolicyStatus.Count -gt 0) {
        $output = @($output | Where-Object { $_.PolicyStatus -in $PolicyStatus })
    }

    if ($ActiveOnly) {
        $output = @($output | Where-Object { $_.HealthStatus -eq 'Active' })
    }

    if ($DlpEnabledOnly) {
        $output = @($output | Where-Object IsDlpEnabled)
    }

    return @($output)
}
