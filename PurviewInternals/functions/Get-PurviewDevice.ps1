function Get-PurviewDevice {
    <#
    .SYNOPSIS
    Gets device inventory from one or more Purview pages.

    .PARAMETER PageIndex
    The starting page index. The default is 1, matching the first request observed in the Purview Devices view. The cmdlet also accepts an explicit index of 0.

    .PARAMETER PageSize
    The requested number of devices per page, before local filtering. The default is 50.

    .PARAMETER MaxPages
    The maximum number of pages to request, starting at PageIndex. The default is 1. An empty page or a repeated set of machine IDs ends the scan early.

    .PARAMETER All
    Retrieves pages until an empty response. Cannot be combined with MaxPages.
    A missing or repeated machine identifier is an error because results may be incomplete.

    .PARAMETER BandwidthExceededOnly
    Filters to devices with an explicitly true HasDlpACBandwidthExceeded flag.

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
        [int]$MaxPages = 1,

        [switch]$All,

        [switch]$BandwidthExceededOnly
    )

    if ($All -and $PSBoundParameters.ContainsKey('MaxPages')) {
        throw 'All cannot be combined with MaxPages.'
    }
    if (-not $All -and [long]$PageIndex + $MaxPages - 1 -gt [int]::MaxValue) {
        throw 'The requested device page range exceeds the maximum page index.'
    }

    $route = Get-PurviewRegisteredRoute -Name 'GetPurviewDevice'
    $headers = Get-PurviewDevicePageHeader -TenantId $TenantId
    $seenPages = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $seenMachineIds = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $devices = [System.Collections.Generic.List[object]]::new()
    $index = $PageIndex
    $pagesRead = 0
    do {
        $query = 'lookingBackInDays={0}&pageSize={1}&pageIndex={2}' -f $LookingBackInDays, $PageSize, $index
        $response = Invoke-PurviewProxyRequest -Path ('{0}?{1}' -f ([string]$route.path), $query) -Method ([string]$route.method) -Headers $headers -TenantId $TenantId
        $page = if ($null -ne $response -and $response.PSObject.Properties['value']) { $response.value } else { $response }
        $page = @($page | Where-Object { $null -ne $_ })
        if ($page.Count -eq 0) {
            break
        }

        $unrecognized = $page | Where-Object {
            -not $_.PSObject.Properties['ComputerDnsName'] -and -not $_.PSObject.Properties['SenseMachineId']
        } | Select-Object -First 1
        if ($null -ne $unrecognized) {
            throw "Purview device inventory returned an unrecognized response on page $index."
        }

        if ($All) {
            foreach ($device in $page) {
                if ([string]::IsNullOrWhiteSpace([string]$device.SenseMachineId)) {
                    throw 'Cannot safely retrieve all device pages: a device has no SenseMachineId.'
                }
                if (-not $seenMachineIds.Add([string]$device.SenseMachineId)) {
                    throw 'Device pagination returned a repeated machine. The inventory may have changed or the server ignored PageIndex; retry the query.'
                }
            }
        }
        elseif ($MaxPages -gt 1) {
            $machineIds = @($page.SenseMachineId | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Sort-Object)
            if ($machineIds.Count -eq $page.Count) {
                $pageKey = ConvertTo-Json -InputObject $machineIds -Compress
                if (-not $seenPages.Add($pageKey)) {
                    Write-Warning "Purview device inventory repeated a page at index $index. Results may be incomplete."
                    break
                }
            }
        }

        foreach ($device in $page) {
            $devices.Add($device)
        }
        $pagesRead++
        if (-not $All -and $pagesRead -ge $MaxPages) {
            break
        }
        if ($index -eq [int]::MaxValue) {
            throw 'Device pagination exceeded the supported PageIndex range.'
        }
        $index++
    } while ($true)

    $output = foreach ($device in $devices) {
        [pscustomobject][ordered]@{
            Name                                = $device.ComputerDnsName
            UserPrincipalName                   = $device.DlpUpn
            OsPlatform                          = $device.OsPlatform
            OsVersion                           = $device.OsVersion
            HealthStatus                        = $device.HealthStatus
            LastSeen                            = if ($device.LastSeen) { [datetime]$device.LastSeen } else { $null }
            SenseMachineId                      = $device.SenseMachineId
            ConfigurationStatus                 = $device.ConfigurationStatus
            PolicyStatus                        = $device.PolicyStatus
            DlpPolicyLastModifiedTimeUtc        = if ($device.DlpPolicyLastModifiedTimeUTC) { [datetime]$device.DlpPolicyLastModifiedTimeUTC } else { $null }
            IsDlpEnabled                        = [bool]$device.IsDlpEnabled
            HasDlpACBandwidthExceeded           = if ($null -ne $device.HasDlpACBandwidthExceeded) { [bool]$device.HasDlpACBandwidthExceeded } else { $null }
            HasValidUpn                         = [bool]$device.HasDlpValidUpn
            HasAccessibilityAccessApproved      = [bool]$device.IsDlpAccessibilityAccessApproved
            HasFullDiskAccessApproved           = [bool]$device.IsDlpFullDiskAccessApproved
            IsEndpointSecurityClientCreated     = [bool]$device.IsDlpEndpointSecurityClientCreated
            IsNetworkAgentStarted               = [bool]$device.IsDlpNetworkAgentStarted
            IsDefenderRealTimeProtectionEnabled = [bool]$device.IsDefenderRealTimeProtectionEnabled
            IsDefenderBehaviorMonitoringEnabled = [bool]$device.IsDefenderBehaviorMonitoringEnabled
            DefenderEngineVersion               = $device.DefenderEngineVersion
            DefenderMoCampVersion               = $device.DefenderMoCampVersion
            DefenderPackageVersionForMac        = $device.DefenderPackageVersionForMac
            DefenderVersionStatus               = $device.DefenderVersionStatus
            OsProcessor                         = $device.OsProcessor
            OsBuild                             = $device.OsBuild
            OsRevision                          = $device.OsRevision
            LastIpAddress                       = $device.LastIpAddress
            FirstTimeOnboardedUtc               = if ($device.FirstTimeOnboardedUTC) { [datetime]$device.FirstTimeOnboardedUTC } else { $null }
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

    if ($BandwidthExceededOnly) {
        $output = @($output | Where-Object { $_.HasDlpACBandwidthExceeded -eq $true })
    }

    return @($output)
}
