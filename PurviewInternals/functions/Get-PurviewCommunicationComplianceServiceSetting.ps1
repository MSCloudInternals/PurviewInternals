function Get-PurviewCommunicationComplianceServiceSetting {
    <#
    .SYNOPSIS
    Gets Communication Compliance service settings from Purview.

    .EXAMPLE
    Get-PurviewCommunicationComplianceServiceSetting

    Returns the current Communication Compliance service setting for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'CommunicationCompliance' -TenantId $TenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetCommunicationComplianceServiceSetting' -Headers $headers -TenantId $TenantId

    return [pscustomobject][ordered]@{
        Id                  = [string]$response.Id
        IsMaintenanceMode   = $true -eq (ConvertFrom-PurviewBooleanValue $response.IsMaintenanceMode)
        ShouldRedirectToCcs = $true -eq (ConvertFrom-PurviewBooleanValue $response.ShouldRedirectToCcs)
        Raw                 = $response
    }
}
