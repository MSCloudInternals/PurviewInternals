function Get-PurviewDevice {
    <#
    .SYNOPSIS
    Lists endpoint DLP devices, optionally retrieving every page.
    .PARAMETER All
    Retrieves pages starting at PageIndex until the server returns a short or
    empty page. Filters are applied after retrieval, not used to stop paging.
    .PARAMETER PageIndex
    The one-based page to retrieve, or the first page when All is specified.
    .PARAMETER BandwidthExceededOnly
    Filters to devices whose reported HasDlpACBandwidthExceeded flag is true.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [string]$Name,

        [string]$UserPrincipalName,

        [string[]]$OsPlatform,

        [string[]]$HealthStatus,

        [string[]]$ConfigurationStatus,

        [string[]]$PolicyStatus,

        [int]$LookingBackInDays = 30,

        [ValidateRange(1, [int]::MaxValue)]
        [int]$PageSize = 50,

        [ValidateRange(1, [int]::MaxValue)]
        [int]$PageIndex = 1,

        [switch]$ActiveOnly,

        [switch]$DlpEnabledOnly,

        [string]$TenantId,

        [switch]$All,

        [switch]$BandwidthExceededOnly
    )

    $route = Get-PurviewRegisteredRoute -Name 'GetPurviewDevice'
    $headers = Get-PurviewDevicePageHeader -TenantId $TenantId
    $devices = [System.Collections.Generic.List[object]]::new()
    $seenMachineIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    do {
        $query = 'lookingBackInDays={0}&pageSize={1}&pageIndex={2}' -f $LookingBackInDays, $PageSize, $PageIndex
        $response = Invoke-PurviewProxyRequest -Path ('{0}?{1}' -f ([string]$route.path), $query) -Method ([string]$route.method) -Headers $headers -TenantId $TenantId
        $page = @($response | Where-Object { $null -ne $_ })
        foreach ($device in $page) {
            if ($All) {
                if ([string]::IsNullOrWhiteSpace([string]$device.SenseMachineId)) {
                    throw 'Cannot safely retrieve all device pages: a device has no SenseMachineId.'
                }
                if (-not $seenMachineIds.Add([string]$device.SenseMachineId)) {
                    throw 'Device pagination returned a repeated machine. The inventory may have changed or the server ignored PageIndex; retry the query.'
                }
            }
            $devices.Add($device)
        }

        if (-not $All -or $page.Count -lt $PageSize) {
            break
        }
        if ($PageIndex -eq [int]::MaxValue) {
            throw 'Device pagination exceeded the supported PageIndex range.'
        }
        $PageIndex++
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
            DefenderMoCampVersion                = $device.DefenderMoCampVersion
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
