function Get-PurviewCommunicationComplianceServiceSetting {
    <#
    .SYNOPSIS
    Gets Communication Compliance service settings from Purview.

    .EXAMPLE
    Get-PurviewCommunicationComplianceServiceSetting | Select-Object IsMaintenanceMode, ShouldRedirectToCcs

    Shows whether maintenance or redirection affects the service.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'CommunicationCompliance' -TenantId $TenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetCommunicationComplianceServiceSetting' -Headers $headers -TenantId $TenantId -PreserveJsonArray
    Assert-PurviewCommunicationResponse -Response $response

    return [pscustomobject][ordered]@{
        Id                  = [string]$response.Id
        IsMaintenanceMode   = $true -eq (ConvertFrom-PurviewBooleanValue $response.IsMaintenanceMode)
        ShouldRedirectToCcs = $true -eq (ConvertFrom-PurviewBooleanValue $response.ShouldRedirectToCcs)
        Raw                 = $response
    }
}
