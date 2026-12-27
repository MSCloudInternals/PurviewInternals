function Get-PurviewCommunicationComplianceSetting {
    <#
    .SYNOPSIS
    Gets Communication Compliance settings from Purview.

    .EXAMPLE
    Get-PurviewCommunicationComplianceSetting -SettingType Privacy

    Returns the privacy configuration without requesting every setting group.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateSet('CrossPolicyRemediation', 'PolicyMatchPreservation', 'Privacy')]
        [string[]]$SettingType = @('Privacy', 'CrossPolicyRemediation', 'PolicyMatchPreservation'),

        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'CommunicationCompliance' -TenantId $TenantId
    $routeNamesBySettingType = @{
        CrossPolicyRemediation = 'GetCommunicationComplianceCrossPolicyRemediationSetting'
        PolicyMatchPreservation = 'GetCommunicationCompliancePolicyMatchPreservationSetting'
        Privacy = 'GetCommunicationCompliancePrivacySetting'
    }

    $settings = foreach ($currentSettingType in ($SettingType | Select-Object -Unique)) {
        $response = Invoke-PurviewRegisteredRoute -Name $routeNamesBySettingType[$currentSettingType] -Headers $headers -TenantId $TenantId -PreserveJsonArray
        Assert-PurviewCommunicationResponse -Response $response
        $parsedValue = $null
        if ($response -and $response.PSObject.Properties['Value'] -and -not [string]::IsNullOrWhiteSpace([string]$response.Value)) {
            try {
                $parsedValue = [string]$response.Value | ConvertFrom-Json -Depth 20
            }
            catch {
                $parsedValue = [string]$response.Value
            }
        }

        [pscustomobject][ordered]@{
            SettingType          = if ([string]::IsNullOrWhiteSpace([string]$response.SettingType)) { $currentSettingType } else { [string]$response.SettingType }
            Value                = [string]$response.Value
            ParsedValue          = $parsedValue
            Id                   = [string]$response.Id
            SecondaryKey         = [string]$response.SecondaryKey
            CreatedDateTime      = ConvertFrom-PurviewDateTimeValue $response.CreatedDateTime
            LastModifiedDateTime = ConvertFrom-PurviewDateTimeValue $response.LastModifiedDateTime
            Raw                  = $response
        }
    }

    return @($settings)
}
