function Get-PurviewInformationBarrierPolicyApplication {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Status,

        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'InformationBarrier' -TenantId $TenantId -RefererPath '/informationbarrier/applications'
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewInformationBarrierPolicyApplicationStatus' -Headers $headers -TenantId $TenantId
    $applications = @(${response}?.ResultData | Where-Object { $null -ne $_ })

    $resolveValue = {
        param(
            [object]$InputObject,
            [string[]]$CandidateNames
        )

        foreach ($candidateName in $CandidateNames) {
            if ($InputObject.PSObject.Properties.Name -contains $candidateName) {
                $candidateValue = $InputObject.$candidateName
                if ($null -ne $candidateValue -and -not [string]::IsNullOrWhiteSpace([string]$candidateValue)) {
                    return $candidateValue
                }
            }
        }

        return $null
    }

    $resolveDateTime = {
        param([object]$Value)

        if ($null -eq $Value -or [string]::IsNullOrWhiteSpace([string]$Value)) {
            return $null
        }

        return [datetime]$Value
    }

    $output = foreach ($application in $applications) {
        $applicationStatus = & $resolveValue $application @('Status', 'ApplicationStatus', 'State')
        $progress = & $resolveValue $application @('Progress', 'ProgressPercent', 'PercentComplete')

        [pscustomobject][ordered]@{
            ApplicationId  = if ($null -ne (& $resolveValue $application @('Id', 'Guid', 'Identity', 'JobId', 'Name'))) { [string](& $resolveValue $application @('Id', 'Guid', 'Identity', 'JobId', 'Name')) } else { $null }
            Status         = if ($null -ne $applicationStatus) { [string]$applicationStatus } else { $null }
            Progress       = if ($null -ne $progress) { [string]$progress } else { $null }
            CreationTime   = & $resolveDateTime (& $resolveValue $application @('CreationTime', 'CreationTimeUtc', 'CreatedDateTime'))
            StartTime      = & $resolveDateTime (& $resolveValue $application @('StartTime', 'StartTimeUtc'))
            EndTime        = & $resolveDateTime (& $resolveValue $application @('EndTime', 'EndTimeUtc', 'CompletedTime', 'CompletedTimeUtc'))
            Raw            = $application
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Status)) {
        $output = @($output | Where-Object { $_.Status -like $Status })
    }

    return @($output)
}
