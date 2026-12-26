function Get-PurviewCommunicationCompliancePolicy {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [switch]$SystemOnly,

        [string]$TenantId
    )

    $headers = Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath '/settings/application-settings/communicationcompliance' -ClientPage '/settings/application-settings/communicationcompliance'
    $response = Invoke-PurviewRegisteredRoute -Name 'GetCommunicationCompliancePolicy' -Headers $headers -TenantId $TenantId
    $policies = if ($response -and $response.PSObject.Properties['value']) {
        @($response.value)
    }
    else {
        @($response)
    }

    $output = foreach ($policy in $policies) {
        $workloads = @(
            @($policy.RefRule.RevieweeContentSources) |
                ForEach-Object { @($_.Workloads) } |
                Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } |
                Select-Object -Unique
        )

        [pscustomobject][ordered]@{
            Id                   = $policy.Id
            Name                 = $policy.Name
            Description          = $policy.Description
            IsSystemPolicy       = $true -eq (ConvertFrom-PurviewBooleanValue $policy.IsSystemPolicy)
            State                = $policy.Status.State
            PolicyHealthState    = $policy.PolicyHealth.SupervisionPolicyState
            PendingCount         = $policy.PendingCount
            ResolvedCount        = $policy.ResolvedCount
            EscalatedCount       = $policy.EscalatedCount
            ReviewerCount        = @($policy.Reviewers).Count
            Reviewers            = @($policy.Reviewers)
            Workloads            = $workloads
            CreatedBy            = $policy.CreatedBy
            CreatedDateTime      = $policy.CreatedDateTime
            LastModifiedDateTime = $policy.LastModifiedDateTime
            CaseId               = $policy.CaseId
            Raw                  = $policy
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.Name -like $Name })
    }

    if ($SystemOnly) {
        $output = @($output | Where-Object IsSystemPolicy)
    }

    return @($output)
}
