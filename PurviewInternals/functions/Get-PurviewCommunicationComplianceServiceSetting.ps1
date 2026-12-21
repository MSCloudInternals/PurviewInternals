function Get-PurviewCommunicationComplianceServiceSetting {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'CommunicationCompliance' -TenantId $TenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetCommunicationComplianceServiceSetting' -Headers $headers -TenantId $TenantId

    return [pscustomobject][ordered]@{
        Id                  = [string]$response.Id
        IsMaintenanceMode   = [bool]$response.IsMaintenanceMode
        ShouldRedirectToCcs = [bool]$response.ShouldRedirectToCcs
        Raw                 = $response
    }
}
