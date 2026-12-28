function Get-PurviewEndpointDlpJustInTimeProtectionSetting {
    <#
    .SYNOPSIS
    Gets Endpoint DLP just-in-time protection settings from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpJustInTimeProtectionSetting | Select-Object Status, Mode, Enabled

    Checks the protection mode used while classification is pending.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'JustInTimeProtection' -TenantId $TenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewEndpointDlpJustInTimeProtection' -Headers $headers -TenantId $TenantId

    # Only a successful empty result represents an absent configuration.
    if ($null -eq $response.ResultData -or @($response.ResultData).Count -gt 1 -or
        (Test-PurviewComplianceAdminError -Response $response)) {
        throw 'Just-in-time protection settings are unavailable.'
    }

    $record = @($response.ResultData)[0]
    if ($response.ResultData -is [array] -and $response.ResultData.Count -eq 0) {
        return [pscustomobject][ordered]@{
            Name                      = $null
            Identity                  = $null
            Status                    = 'NotConfigured'
            Mode                      = $null
            Enabled                   = $false
            FallbackAction            = $null
            CustomNotificationEnabled = $null
            EndpointScope             = @()
            EndpointScopeDisplayName  = @()
            Workload                  = $null
            PolicyCategory            = $null
            Description               = 'Endpoint DLP just-in-time protection is not configured.'
            RawEndpointConfig         = $null
            Raw                       = $null
            RawResponse               = $response
        }
    }

    $endpointConfig = ConvertFrom-PurviewJsonValue -Value $record.EndpointConfig
    $endpointDeviceConfig = $null
    if ($record.PSObject.Properties.Name -contains 'WorkloadJitConfigs' -and $null -ne $record.WorkloadJitConfigs) {
        $workloadJitConfigs = $record.WorkloadJitConfigs
        if ($workloadJitConfigs.PSObject.Properties.Name -contains 'JitWorkloadConfigs' -and $null -ne $workloadJitConfigs.JitWorkloadConfigs) {
            $jitWorkloadConfigs = $workloadJitConfigs.JitWorkloadConfigs
            if ($jitWorkloadConfigs.PSObject.Properties.Name -contains 'EndpointDevices') {
                $endpointDeviceConfig = $jitWorkloadConfigs.EndpointDevices
            }
        }
    }

    if ($null -eq $endpointDeviceConfig) {
        $endpointDeviceConfig = $endpointConfig
    }

    $scope = [System.Collections.Generic.List[object]]::new()
    $scopeDisplayName = [System.Collections.Generic.List[object]]::new()
    foreach ($location in @($record.EndpointDlpLocation)) {
        if ($null -eq $location) {
            continue
        }

        if ($location -is [string]) {
            if (-not [string]::IsNullOrWhiteSpace($location)) {
                $scope.Add([string]$location)
                $scopeDisplayName.Add([string]$location)
            }

            continue
        }

        $locationName = if ($location.PSObject.Properties.Name -contains 'Name') {
            [string]$location.Name
        }
        else {
            $null
        }

        $locationDisplayName = if ($location.PSObject.Properties.Name -contains 'DisplayName' -and -not [string]::IsNullOrWhiteSpace([string]$location.DisplayName)) {
            [string]$location.DisplayName
        }
        else {
            $locationName
        }

        if (-not [string]::IsNullOrWhiteSpace($locationName)) {
            $scope.Add($locationName)
        }

        if (-not [string]::IsNullOrWhiteSpace($locationDisplayName)) {
            $scopeDisplayName.Add($locationDisplayName)
        }
    }

    $identity = if ($record.PSObject.Properties.Name -contains 'Identity') {
        [string]$record.Identity
    }
    else {
        $null
    }

    $name = if ($record.PSObject.Properties.Name -contains 'Name') {
        [string]$record.Name
    }
    else {
        $null
    }

    $mode = if ($record.PSObject.Properties.Name -contains 'Mode') {
        [string]$record.Mode
    }
    else {
        $null
    }

    $hasIdentity = -not [string]::IsNullOrWhiteSpace($identity) -or -not [string]::IsNullOrWhiteSpace($name)
    if (-not $hasIdentity) {
        throw 'Just-in-time protection settings are unavailable.'
    }

    $enabled = ConvertFrom-PurviewBooleanValue $record.Enabled
    $status = if ($mode -eq 'PendingDeletion') {
        'PendingDeletion'
    }
    elseif ($null -eq $enabled) {
        'Unknown'
    }
    elseif ($enabled -and $scope.Count -gt 0) {
        'Enabled'
    }
    else {
        'Disabled'
    }

    $fallbackAction = if ($null -ne $endpointDeviceConfig -and $endpointDeviceConfig.PSObject.Properties.Name -contains 'JitFallbackAction') {
        [string]$endpointDeviceConfig.JitFallbackAction
    }
    else {
        $null
    }

    return [pscustomobject][ordered]@{
        Name                      = if (-not [string]::IsNullOrWhiteSpace($name)) { $name } elseif (-not [string]::IsNullOrWhiteSpace($identity)) { $identity } else { $null }
        Identity                  = if (-not [string]::IsNullOrWhiteSpace($identity)) { $identity } else { $name }
        Status                    = $status
        Mode                      = $mode
        Enabled                   = if ($status -eq 'Unknown') { $null } else { $status -eq 'Enabled' }
        FallbackAction            = $fallbackAction
        CustomNotificationEnabled = ConvertFrom-PurviewBooleanValue $endpointDeviceConfig.IsJitCustomNotificationEnabled
        EndpointScope             = @($scope)
        EndpointScopeDisplayName  = @($scopeDisplayName)
        Workload                  = if ($record.PSObject.Properties.Name -contains 'Workload') { [string]$record.Workload } else { $null }
        PolicyCategory            = if ($record.PSObject.Properties.Name -contains 'PolicyCategory') { [string]$record.PolicyCategory } else { $null }
        Description               = switch ($status) {
            'Enabled' { 'Endpoint DLP just-in-time protection is enabled.' }
            'PendingDeletion' { 'Endpoint DLP just-in-time protection is disabled and pending backend deletion.' }
            'Unknown' { 'Endpoint DLP just-in-time protection status is unknown.' }
            'Disabled' { 'Endpoint DLP just-in-time protection is disabled.' }
            default { 'Endpoint DLP just-in-time protection is not configured.' }
        }
        RawEndpointConfig         = $endpointDeviceConfig
        Raw                       = $record
        RawResponse               = $response
    }
}
