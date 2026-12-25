function Get-PurviewAlertPolicy {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$Workload,

        [switch]$EnabledOnly,

        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'ComplianceAlerts' -TenantId $TenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetProtectionAlert' -Headers $headers -TenantId $TenantId
    $policies = @(${response}?.ResultData | Where-Object { $null -ne $_ })

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $policies = @($policies | Where-Object { $_.Name -like $Name -or $_.Policy -like $Name })
    }

    if (-not [string]::IsNullOrWhiteSpace($Workload)) {
        $policies = @($policies | Where-Object { $_.Workload -like $Workload })
    }

    $output = foreach ($policy in $policies) {
        $enabled = $false -eq (ConvertFrom-PurviewBooleanValue $policy.Disabled)
        if ($EnabledOnly -and -not $enabled) {
            continue
        }

        $dlpRuleId = $null
        if ([string]$policy.ExternalScenarioData -match '"DlpRuleId":"([^"]+)"') {
            $dlpRuleId = $Matches[1]
        }

        [pscustomobject][ordered]@{
            Name                 = $policy.Name
            Policy               = $policy.Policy
            Workload             = $policy.Workload
            Severity             = $policy.Severity
            Enabled              = $enabled
            Mode                 = $policy.Mode
            Priority             = $policy.Priority
            IsSystemRule         = $true -eq (ConvertFrom-PurviewBooleanValue $policy.IsSystemRule)
            NotificationEnabled  = $true -eq (ConvertFrom-PurviewBooleanValue $policy.NotificationEnabled)
            NotificationTargets  = @($policy.NotifyUser)
            Operations           = @($policy.Operation)
            DlpRuleId            = $dlpRuleId
            CreatedBy            = $policy.CreatedBy
            LastModifiedBy       = $policy.LastModifiedBy
            WhenCreatedUtc       = $policy.WhenCreatedUTC
            WhenChangedUtc       = $policy.WhenChangedUTC
            Raw                  = $policy
        }
    }

    return @($output)
}
