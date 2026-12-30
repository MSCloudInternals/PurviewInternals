function Get-PurviewCopilotDataShareSetting {
    <#
    .SYNOPSIS
        Reads Security Copilot data-sharing settings from the Purview portal.
    .DESCRIPTION
        Uses the active Purview portal session and returns the settings payload.
        Omitted properties remain absent and explicit null and false values are preserved.
        The payload describes settings. Entitlements and effective permissions require separate evidence.
    .PARAMETER TenantId
        Tenant ID to pass through the existing Purview Proxy transport. Defaults to the active connection's tenant.
    .EXAMPLE
        Get-PurviewCopilotDataShareSetting
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetCopilotDataShareSettings' -TenantId $TenantId -PreserveJsonDateStrings
}
