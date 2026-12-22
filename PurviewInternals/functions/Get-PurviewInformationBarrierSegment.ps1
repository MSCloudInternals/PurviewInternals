function Get-PurviewInformationBarrierSegment {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'InformationBarrier' -TenantId $TenantId -RefererPath '/informationbarrier/segments'
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewInformationBarrierSegment' -Headers $headers -TenantId $TenantId
    $segments = @(${response}?.ResultData | Where-Object { $null -ne $_ })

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

    $output = foreach ($segment in $segments) {
        $segmentName = & $resolveValue $segment @('Name')
        $displayName = & $resolveValue $segment @('DisplayName')
        $segmentId = & $resolveValue $segment @('ImmutableIdentity', 'ExoSegmentId', 'Guid', 'Identity', 'Id')
        $membersCount = & $resolveValue $segment @('MembersCount')
        $priority = & $resolveValue $segment @('Priority')
        $guid = & $resolveValue $segment @('Guid')
        $identity = (& $resolveValue $segment @('Identity')) ?? $segmentId
        $exoSegmentId = & $resolveValue $segment @('ExoSegmentId')
        $distributionResults = if ($segment.PSObject.Properties.Name -contains 'DistributionResults') { $segment.DistributionResults } else { $null }
        $policyConstraints = if ($segment.PSObject.Properties.Name -contains 'PolicyConstraints') { @($segment.PolicyConstraints) } else { @() }

        [pscustomobject][ordered]@{
            Name                   = if ($null -ne $segmentName) { [string]$segmentName } else { $null }
            DisplayName            = if ($null -ne $displayName) { [string]$displayName } else { if ($null -ne $segmentName) { [string]$segmentName } else { $null } }
            SegmentId              = if ($null -ne $segmentId) { [string]$segmentId } else { $null }
            Identity               = if ($null -ne $identity) { [string]$identity } else { $null }
            Guid                   = if ($null -ne $guid) { [string]$guid } else { $null }
            ExoSegmentId           = if ($null -ne $exoSegmentId) { [string]$exoSegmentId } else { $null }
            UserGroupFilter        = if ($segment.PSObject.Properties.Name -contains 'UserGroupFilter') { [string]$segment.UserGroupFilter } else { $null }
            Description            = if ($segment.PSObject.Properties.Name -contains 'Description') { [string]$segment.Description } else { $null }
            SegmentType            = if ($segment.PSObject.Properties.Name -contains 'SegmentType') { [string]$segment.SegmentType } else { $null }
            State                  = if ($segment.PSObject.Properties.Name -contains 'State') { [string]$segment.State } else { $null }
            Workload               = if ($segment.PSObject.Properties.Name -contains 'Workload') { [string]$segment.Workload } else { $null }
            Mode                   = if ($segment.PSObject.Properties.Name -contains 'Mode') { [string]$segment.Mode } else { $null }
            Enabled                = & $resolveBoolean (& $resolveValue $segment @('Enabled'))
            ReadOnly               = & $resolveBoolean (& $resolveValue $segment @('ReadOnly'))
            IsValid                = & $resolveBoolean (& $resolveValue $segment @('IsValid'))
            Priority               = if ($null -ne $priority) { [int]$priority } else { $null }
            MembersCount           = if ($null -ne $membersCount) { [int]$membersCount } else { $null }
            DistributionStatus     = if ($segment.PSObject.Properties.Name -contains 'DistributionStatus') { [string]$segment.DistributionStatus } else { $null }
            DistributionResults    = $distributionResults
            PolicyConstraints      = $policyConstraints
            CreatedBy              = if ($segment.PSObject.Properties.Name -contains 'CreatedBy') { [string]$segment.CreatedBy } else { $null }
            LastModifiedBy         = if ($segment.PSObject.Properties.Name -contains 'LastModifiedBy') { [string]$segment.LastModifiedBy } else { $null }
            CreatedDateTime        = & $resolveDateTime (& $resolveValue $segment @('CreatedDateTime', 'CreationTime', 'CreationTimeUtc'))
            LastModifiedDateTime   = & $resolveDateTime (& $resolveValue $segment @('LastModifiedDateTime', 'ModificationTime', 'ModificationTimeUtc'))
            Raw                    = $segment
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.Name -like $Name -or $_.DisplayName -like $Name })
    }

    return @($output)
}
