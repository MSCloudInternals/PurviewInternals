function Get-PurviewInformationBarrierPolicy {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'InformationBarrier' -TenantId $TenantId -RefererPath '/informationbarrier/policies'
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewInformationBarrierPolicy' -Headers $headers -TenantId $TenantId
    $policies = @(${response}?.ResultData | Where-Object { $null -ne $_ })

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

    $resolveBoolean = {
        param([object]$Value)

        if ($null -eq $Value) {
            return $null
        }

        if ($Value -is [bool]) {
            return $Value
        }

        $parsedValue = $false
        if ([bool]::TryParse([string]$Value, [ref]$parsedValue)) {
            return $parsedValue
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

    $output = foreach ($policy in $policies) {
        $policyName = & $resolveValue $policy @('Name')
        $displayName = & $resolveValue $policy @('DisplayName')
        $policyId = & $resolveValue $policy @('ImmutableIdentity', 'ExoPolicyId', 'Guid', 'Identity', 'Id')
        $identity = (& $resolveValue $policy @('Identity')) ?? $policyId
        $assignedSegment = & $resolveValue $policy @('AssignedSegment', 'SegmentA')
        $segmentsBlocked = @($(if ($policy.PSObject.Properties.Name -contains 'SegmentsBlocked') { $policy.SegmentsBlocked } elseif ($policy.PSObject.Properties.Name -contains 'SegmentB' -and -not [string]::IsNullOrWhiteSpace([string]$policy.SegmentB)) { [string]$policy.SegmentB } else { @() }))
        $segmentsAllowed = @($(if ($policy.PSObject.Properties.Name -contains 'SegmentsAllowed') { $policy.SegmentsAllowed } else { @() }))
        $applicationMode = if ($policy.PSObject.Properties.Name -contains 'ApplicationMode' -and -not [string]::IsNullOrWhiteSpace([string]$policy.ApplicationMode)) {
            [string]$policy.ApplicationMode
        }
        elseif ((& $resolveBoolean (& $resolveValue $policy @('BlockCommunication'))) -eq $true -or (& $resolveBoolean (& $resolveValue $policy @('BlockVisibility'))) -eq $true -or $segmentsBlocked.Count -gt 0) {
            'Block'
        }
        elseif ($segmentsAllowed.Count -gt 0) {
            'Allow'
        }
        else {
            $null
        }

        [pscustomobject][ordered]@{
            Name                   = if ($null -ne $policyName) { [string]$policyName } else { $null }
            DisplayName            = if ($null -ne $displayName) { [string]$displayName } else { if ($null -ne $policyName) { [string]$policyName } else { $null } }
            PolicyId               = if ($null -ne $policyId) { [string]$policyId } else { $null }
            Identity               = if ($null -ne $identity) { [string]$identity } else { $null }
            Guid                   = if ($policy.PSObject.Properties.Name -contains 'Guid') { [string]$policy.Guid } else { $null }
            ExoPolicyId            = if ($policy.PSObject.Properties.Name -contains 'ExoPolicyId') { [string]$policy.ExoPolicyId } else { $null }
            State                  = if ($policy.PSObject.Properties.Name -contains 'State') { [string]$policy.State } elseif ($policy.PSObject.Properties.Name -contains 'Status') { [string]$policy.Status } else { $null }
            AssignedSegment        = if ($null -ne $assignedSegment) { [string]$assignedSegment } else { $null }
            SegmentsAllowed        = $segmentsAllowed
            SegmentsBlocked        = $segmentsBlocked
            SegmentA               = if ($policy.PSObject.Properties.Name -contains 'SegmentA') { [string]$policy.SegmentA } elseif ($null -ne $assignedSegment) { [string]$assignedSegment } else { $null }
            SegmentB               = if ($policy.PSObject.Properties.Name -contains 'SegmentB') { [string]$policy.SegmentB } elseif ($segmentsBlocked.Count -gt 0) { [string]$segmentsBlocked[0] } elseif ($segmentsAllowed.Count -gt 0) { [string]$segmentsAllowed[0] } else { $null }
            ApplicationMode        = $applicationMode
            BlockCommunication     = & $resolveBoolean (& $resolveValue $policy @('BlockCommunication'))
            BlockVisibility        = & $resolveBoolean (& $resolveValue $policy @('BlockVisibility'))
            ModerationAllowed      = & $resolveBoolean (& $resolveValue $policy @('ModerationAllowed'))
            Mode                   = if ($policy.PSObject.Properties.Name -contains 'Mode') { [string]$policy.Mode } else { $null }
            Enabled                = & $resolveBoolean (& $resolveValue $policy @('Enabled'))
            ReadOnly               = & $resolveBoolean (& $resolveValue $policy @('ReadOnly'))
            IsValid                = & $resolveBoolean (& $resolveValue $policy @('IsValid'))
            Priority               = if ($policy.PSObject.Properties.Name -contains 'Priority' -and $null -ne $policy.Priority) { [int]$policy.Priority } else { $null }
            DistributionStatus     = if ($policy.PSObject.Properties.Name -contains 'DistributionStatus') { [string]$policy.DistributionStatus } else { $null }
            CreatedBy              = if ($policy.PSObject.Properties.Name -contains 'CreatedBy') { [string]$policy.CreatedBy } else { $null }
            LastModifiedBy         = if ($policy.PSObject.Properties.Name -contains 'LastModifiedBy') { [string]$policy.LastModifiedBy } else { $null }
            Description            = if ($policy.PSObject.Properties.Name -contains 'Description') { [string]$policy.Description } else { $null }
            CreatedDateTime        = & $resolveDateTime (& $resolveValue $policy @('CreatedDateTime', 'CreationTime', 'CreationTimeUtc'))
            LastModifiedDateTime   = & $resolveDateTime (& $resolveValue $policy @('LastModifiedDateTime', 'ModificationTime', 'ModificationTimeUtc'))
            Raw                    = $policy
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.Name -like $Name -or $_.DisplayName -like $Name })
    }

    return @($output)
}
