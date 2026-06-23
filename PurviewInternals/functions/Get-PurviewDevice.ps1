function Get-PurviewDevice {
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

        [int]$PageSize = 50,

        [int]$PageIndex = 1,

        [switch]$ActiveOnly,

        [switch]$DlpEnabledOnly,

        [string]$TenantId
    )

    $route = Get-PurviewRegisteredRoute -Name 'GetPurviewDevice'
    $headers = Get-PurviewDevicePageHeader -TenantId $TenantId
    $query = 'lookingBackInDays={0}&pageSize={1}&pageIndex={2}' -f $LookingBackInDays, $PageSize, $PageIndex
    $response = Invoke-PurviewProxyRequest -Path ('{0}?{1}' -f ([string]$route.path), $query) -Method ([string]$route.method) -Headers $headers -TenantId $TenantId
    $devices = @($response)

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
            HasValidUpn                         = [bool]$device.HasDlpValidUpn
            HasAccessibilityAccessApproved      = [bool]$device.IsDlpAccessibilityAccessApproved
            HasFullDiskAccessApproved           = [bool]$device.IsDlpFullDiskAccessApproved
            IsEndpointSecurityClientCreated     = [bool]$device.IsDlpEndpointSecurityClientCreated
            IsNetworkAgentStarted               = [bool]$device.IsDlpNetworkAgentStarted
            IsDefenderRealTimeProtectionEnabled = [bool]$device.IsDefenderRealTimeProtectionEnabled
            IsDefenderBehaviorMonitoringEnabled = [bool]$device.IsDefenderBehaviorMonitoringEnabled
            DefenderEngineVersion               = $device.DefenderEngineVersion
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

    return @($output)
}
