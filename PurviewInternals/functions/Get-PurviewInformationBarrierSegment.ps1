function Get-PurviewInformationBarrierSegment {
    <#
    .SYNOPSIS
    Gets information barrier segments from Purview.

    .EXAMPLE
    Get-PurviewInformationBarrierSegment -Name 'Finance'

    Returns matching information barrier segments for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'InformationBarrier' -TenantId $TenantId -RefererPath '/informationbarrier/segments'
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewInformationBarrierSegment' -Headers $headers -TenantId $TenantId
    $segments = @(Resolve-PurviewDataInsightsResult -Response $response -ResourceName 'InformationBarrierSegment')

    $resolveValue = {
        param(
            [object]$InputObject,
            [string[]]$CandidateNames
        )

        foreach ($candidateName in $CandidateNames) {
            if ($InputObject.PSObject.Properties.Name -contains $candidateName) {
                $candidateValue = $InputObject.$candidateName
                if ($null -ne $candidateValue -and -not [string]::IsNullOrWhiteSpace([string]$candidateValue)) {
                    return ,$candidateValue
                }
            }
        }

        return $null
    }

    $output = foreach ($segment in $segments) {
        $segmentName = & $resolveValue $segment @('Name')
        $displayName = & $resolveValue $segment @('DisplayName')
        $segmentId = & $resolveValue $segment @('ImmutableIdentity', 'ExoSegmentId', 'Guid', 'Identity', 'Id')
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
            Enabled                = ConvertFrom-PurviewBooleanValue (& $resolveValue $segment @('Enabled'))
            ReadOnly               = ConvertFrom-PurviewBooleanValue (& $resolveValue $segment @('ReadOnly'))
            IsValid                = ConvertFrom-PurviewBooleanValue (& $resolveValue $segment @('IsValid'))
            Priority               = ConvertFrom-PurviewIntegerValue $segment.PSObject.Properties['Priority']?.Value
            MembersCount           = ConvertFrom-PurviewIntegerValue $segment.PSObject.Properties['MembersCount']?.Value
            DistributionStatus     = if ($segment.PSObject.Properties.Name -contains 'DistributionStatus') { [string]$segment.DistributionStatus } else { $null }
            DistributionResults    = $distributionResults
            PolicyConstraints      = $policyConstraints
            CreatedBy              = if ($segment.PSObject.Properties.Name -contains 'CreatedBy') { [string]$segment.CreatedBy } else { $null }
            LastModifiedBy         = if ($segment.PSObject.Properties.Name -contains 'LastModifiedBy') { [string]$segment.LastModifiedBy } else { $null }
            CreatedDateTime        = ConvertFrom-PurviewDateTimeValue (& $resolveValue $segment @('CreatedDateTime', 'CreationTime', 'CreationTimeUtc'))
            LastModifiedDateTime   = ConvertFrom-PurviewDateTimeValue (& $resolveValue $segment @('LastModifiedDateTime', 'ModificationTime', 'ModificationTimeUtc'))
            Raw                    = $segment
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.Name -like $Name -or $_.DisplayName -like $Name })
    }

    return @($output)
}
