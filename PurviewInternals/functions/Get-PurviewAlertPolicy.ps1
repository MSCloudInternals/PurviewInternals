function Get-PurviewAlertPolicy {
    <#
    .SYNOPSIS
    Gets alert policies from Purview.

    .EXAMPLE
    Get-PurviewAlertPolicy -EnabledOnly | Select-Object Name, Severity

    Lists policies whose Disabled flag is explicitly false. Unknown values are excluded.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$Workload,

        [switch]$EnabledOnly,

        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'ComplianceAlerts' -TenantId $TenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetProtectionAlert' -Headers $headers -TenantId $TenantId `
        -RequireHttp200 -ValidateJsonMemberNames -PreserveJsonArray
    $policies = @(Resolve-PurviewDataInsightsResult -Response $response -ResourceName 'AlertPolicy' -ValidateRecordEnvelope)

    # Preserve the alert reader's null omission while checking completion before local filters.
    $invalid = 'Invalid or incomplete alert policy collection.'
    if ($null -ne $response -and $response -isnot [array]) {
        Assert-PurviewPolicyCompletion -Payload $response -Invalid $invalid -RecordCount $policies.Count -Envelope -StrictCounts
        if ($response.ResultCode -eq 204 -and $policies.Count) { throw $invalid }
    }
    $identityFields = Get-PurviewComplianceStableIdentityField -ResourceIdProperty 'Policy'
    foreach ($policy in $policies) {
        if (-not (Get-PurviewComplianceEnvelopeInfo -Record $policy -StableIdentityField $identityFields).HasIdentity) {
            throw $invalid
        }
        Assert-PurviewPolicyCompletion -Payload $policy -Invalid $invalid -RecordCount 1 -StrictCounts
    }

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $policies = @($policies | Where-Object { $_.Name -like $Name -or $_.Policy -like $Name })
    }

    if (-not [string]::IsNullOrWhiteSpace($Workload)) {
        $policies = @($policies | Where-Object { $_.Workload -like $Workload })
    }

    $output = foreach ($policy in $policies) {
        $disabled = ConvertFrom-PurviewBooleanValue $policy.Disabled
        $enabled = if ($null -ne $disabled) { -not $disabled }
        if ($EnabledOnly -and -not $enabled) {
            continue
        }

        $dlpRuleId = $null
        # An optional scenario can be malformed without invalidating the policy itself.
        $scenario = $policy.ExternalScenarioData
        if ($scenario -is [string] -and $scenario.TrimStart().StartsWith('{')) {
            # Keep caught parser diagnostics out of the caller's -ErrorVariable.
            $data = {
                $initialErrorCount = $global:Error.Count
                $oldestError = if ($initialErrorCount) { $global:Error[-1] }
                try {
                    ConvertFrom-PurviewComplianceEnvelopeJson -Value $scenario -AsHashtable -PreserveJsonDateStrings
                }
                catch {
                    Remove-PurviewRequestErrorRecord -Record $_
                    # The decoder's sanitized rethrow can evict one entry at capacity.
                    if ($global:Error.Count -lt $initialErrorCount) {
                        $null = $global:Error.Add($oldestError)
                    }
                }
            }.InvokeReturnAsIs()
            if ($data -is [Collections.IDictionary]) {
                $fields = ConvertTo-PurviewComplianceInputDictionary -Record $data
                if (Get-PurviewComplianceAssignedGuid -Value $fields['DlpRuleId']) {
                    $dlpRuleId = $fields['DlpRuleId']
                }
            }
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
