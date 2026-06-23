function Get-PurviewEndpointDlpApplicationGroup {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [string]$Name,

        [string]$Id,

        [string]$ApplicationName,

        [string]$ExecutableName,

        [switch]$QuarantinedOnly,

        [switch]$FfeEnabledOnly,

        [string]$TenantId
    )

    $headers = Get-PurviewEndpointDlpPageHeader -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    $hasApplicationFilter = (-not [string]::IsNullOrWhiteSpace($ApplicationName)) -or (-not [string]::IsNullOrWhiteSpace($ExecutableName)) -or $QuarantinedOnly -or $FfeEnabledOnly

    $convertBooleanValue = {
        param(
            [object]$Value
        )

        if ($null -eq $Value -or [string]::IsNullOrWhiteSpace([string]$Value)) {
            return $null
        }

        if ($Value -is [bool]) {
            return $Value
        }

        if ([string]$Value -match '^(true|false)$') {
            return [bool]::Parse([string]$Value)
        }

        return [string]$Value
    }

    $output = foreach ($group in @($state.ApplicationGroups)) {
        $applications = foreach ($application in @($group.Apps)) {
            [pscustomobject][ordered]@{
                Name                        = if ($application.PSObject.Properties.Name -contains 'Name') { [string]$application.Name } else { $null }
                ExecutableName              = if ($application.PSObject.Properties.Name -contains 'ExecutableName') { [string]$application.ExecutableName } else { $null }
                FastFileEnumerationEnabled  = & $convertBooleanValue $application.FfeEnabled
                Quarantine                  = & $convertBooleanValue $application.Quarantine
                Raw                         = $application
            }
        }

        if (-not [string]::IsNullOrWhiteSpace($ApplicationName)) {
            $applications = @($applications | Where-Object { $_.Name -like $ApplicationName })
        }

        if (-not [string]::IsNullOrWhiteSpace($ExecutableName)) {
            $applications = @($applications | Where-Object { $_.ExecutableName -like $ExecutableName })
        }

        if ($QuarantinedOnly) {
            $applications = @($applications | Where-Object { $_.Quarantine -eq $true })
        }

        if ($FfeEnabledOnly) {
            $applications = @($applications | Where-Object { $_.FastFileEnumerationEnabled -eq $true })
        }

        if ($hasApplicationFilter -and @($applications).Count -eq 0) {
            continue
        }

        [pscustomobject][ordered]@{
            Name             = if ($group.PSObject.Properties.Name -contains 'Name') { [string]$group.Name } else { $null }
            Id               = if ($group.PSObject.Properties.Name -contains 'Id') { [string]$group.Id } else { $null }
            Description      = if ($group.PSObject.Properties.Name -contains 'Description') { [string]$group.Description } else { $null }
            ApplicationCount = @($applications).Count
            Applications     = @($applications)
            Raw              = $group
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.Name -like $Name })
    }

    if (-not [string]::IsNullOrWhiteSpace($Id)) {
        $output = @($output | Where-Object { $_.Id -eq $Id })
    }

    return @($output)
}
