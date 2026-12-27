function Get-PurviewCommunicationCompliancePolicy {
    <#
    .SYNOPSIS
    Lists Communication Compliance policies in the current service window.

    .PARAMETER AsPage
    Returns the filtered Records array and the service continuation flag HasMorePages.

    .EXAMPLE
    Get-PurviewCommunicationCompliancePolicy -AsPage

    Returns Records and HasMorePages for the source window. A true flag means the returned policies are incomplete.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [switch]$SystemOnly,

        [string]$TenantId,

        [switch]$AsPage
    )

    $headers = Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath '/settings/application-settings/communicationcompliance' -ClientPage '/settings/application-settings/communicationcompliance'
    $response = Invoke-PurviewRegisteredRoute -Name 'GetCommunicationCompliancePolicy' -Headers $headers -TenantId $TenantId -PreserveJsonArray
    if (Test-PurviewComplianceAdminError -Response $response) {
        throw 'Purview reported a communication compliance policy error.'
    }
    $invalidPage = $null -eq $response
    if ($AsPage -and -not $invalidPage) {
        $next = $response.'@odata.nextLink'
        $invalidPage = ($response -isnot [array] -and $response.value -isnot [array]) -or
            ($null -ne $next -and $next -isnot [string])
    }
    if ($invalidPage) {
        throw [System.Management.Automation.ErrorRecord]::new(
            [System.IO.InvalidDataException]::new('Invalid Communication Compliance policy page.'),
            'PurviewCommunicationPolicyResponseInvalid', 'InvalidData', $null)
    }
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
            IsSystemPolicy       = ConvertFrom-PurviewBooleanValue $policy.IsSystemPolicy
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

    $records = @($output | Where-Object { $null -ne $_ })
    if ($AsPage) {
        return [pscustomobject]@{
            Records = $records
            HasMorePages = -not [string]::IsNullOrWhiteSpace($next)
        }
    }
    return $records
}
