function Get-PurviewInformationBarrierPolicy {
    <#
    .SYNOPSIS
    Gets information barrier policies from Purview.

    .EXAMPLE
    Get-PurviewInformationBarrierPolicy -Name 'Separate departments'

    Returns matching information barrier policies for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'InformationBarrier' -TenantId $TenantId -RefererPath '/informationbarrier/policies'
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewInformationBarrierPolicy' -Headers $headers -TenantId $TenantId
    $policies = @(Resolve-PurviewDataInsightsResult -Response $response -ResourceName 'InformationBarrierPolicy')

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

    $output = foreach ($policy in $policies) {
        $policyName = & $resolveValue $policy @('Name')
        $displayName = & $resolveValue $policy @('DisplayName')
        $policyId = & $resolveValue $policy @('ImmutableIdentity', 'ExoPolicyId', 'Guid', 'Identity', 'Id')
        $identity = (& $resolveValue $policy @('Identity')) ?? $policyId
        $assignedSegment = & $resolveValue $policy @('AssignedSegment', 'SegmentA')
        $blocked = if ($policy.PSObject.Properties['SegmentsBlocked']) { $policy.SegmentsBlocked } else { $policy.SegmentB }
        $segmentsBlocked = @($blocked | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $segmentsAllowed = @($policy.SegmentsAllowed | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $applicationMode = if ($policy.PSObject.Properties.Name -contains 'ApplicationMode' -and -not [string]::IsNullOrWhiteSpace([string]$policy.ApplicationMode)) {
            [string]$policy.ApplicationMode
        }
        elseif ((ConvertFrom-PurviewBooleanValue (& $resolveValue $policy @('BlockCommunication'))) -eq $true -or (ConvertFrom-PurviewBooleanValue (& $resolveValue $policy @('BlockVisibility'))) -eq $true -or $segmentsBlocked.Count -gt 0) {
            'Block'
        }
        elseif ($segmentsAllowed.Count -gt 0) {
            'Allow'
        }
        else {
            $null
        }

        $counterpart = if ($applicationMode -eq 'Allow' -and $segmentsAllowed.Count) {
            [string]$segmentsAllowed[0]
        }
        elseif (-not [string]::IsNullOrWhiteSpace($policy.SegmentB)) {
            [string]$policy.SegmentB
        }
        elseif ($segmentsBlocked.Count) {
            [string]$segmentsBlocked[0]
        }
        elseif ($segmentsAllowed.Count) {
            [string]$segmentsAllowed[0]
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
            SegmentB               = $counterpart
            ApplicationMode        = $applicationMode
            BlockCommunication     = ConvertFrom-PurviewBooleanValue (& $resolveValue $policy @('BlockCommunication'))
            BlockVisibility        = ConvertFrom-PurviewBooleanValue (& $resolveValue $policy @('BlockVisibility'))
            ModerationAllowed      = ConvertFrom-PurviewBooleanValue (& $resolveValue $policy @('ModerationAllowed'))
            Mode                   = if ($policy.PSObject.Properties.Name -contains 'Mode') { [string]$policy.Mode } else { $null }
            Enabled                = ConvertFrom-PurviewBooleanValue (& $resolveValue $policy @('Enabled'))
            ReadOnly               = ConvertFrom-PurviewBooleanValue (& $resolveValue $policy @('ReadOnly'))
            IsValid                = ConvertFrom-PurviewBooleanValue (& $resolveValue $policy @('IsValid'))
            Priority               = ConvertFrom-PurviewIntegerValue $policy.PSObject.Properties['Priority']?.Value
            DistributionStatus     = if ($policy.PSObject.Properties.Name -contains 'DistributionStatus') { [string]$policy.DistributionStatus } else { $null }
            CreatedBy              = if ($policy.PSObject.Properties.Name -contains 'CreatedBy') { [string]$policy.CreatedBy } else { $null }
            LastModifiedBy         = if ($policy.PSObject.Properties.Name -contains 'LastModifiedBy') { [string]$policy.LastModifiedBy } else { $null }
            Description            = if ($policy.PSObject.Properties.Name -contains 'Description') { [string]$policy.Description } else { $null }
            CreatedDateTime        = ConvertFrom-PurviewDateTimeValue (& $resolveValue $policy @('CreatedDateTime', 'CreationTime', 'CreationTimeUtc'))
            LastModifiedDateTime   = ConvertFrom-PurviewDateTimeValue (& $resolveValue $policy @('LastModifiedDateTime', 'ModificationTime', 'ModificationTimeUtc'))
            Raw                    = $policy
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.Name -like $Name -or $_.DisplayName -like $Name })
    }

    return @($output)
}
