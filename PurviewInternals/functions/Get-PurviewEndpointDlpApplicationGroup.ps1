function Get-PurviewEndpointDlpApplicationGroup {
    <#
    .SYNOPSIS
    Gets Endpoint DLP application groups from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpApplicationGroup -Name 'Approved finance apps'

    Returns matching Endpoint DLP application groups for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$Id,

        [string]$ApplicationName,

        [string]$ExecutableName,

        [switch]$QuarantinedOnly,

        [switch]$FfeEnabledOnly,

        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    $projectionParameters = @{
        State            = $state
        Name             = $Name
        Id               = $Id
        ApplicationName  = $ApplicationName
        ExecutableName   = $ExecutableName
        QuarantinedOnly  = $QuarantinedOnly
        FfeEnabledOnly   = $FfeEnabledOnly
    }
    return ConvertTo-PurviewEndpointDlpApplicationGroup @projectionParameters
}
