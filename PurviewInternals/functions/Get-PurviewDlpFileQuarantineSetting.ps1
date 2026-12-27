function Get-PurviewDlpFileQuarantineSetting {
    <#
    .SYNOPSIS
    Gets DLP file quarantine settings from Purview.

    .EXAMPLE
    Get-PurviewDlpFileQuarantineSetting

    Returns the current DLP file quarantine setting for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'FileQuarantine' -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    return ConvertTo-PurviewDlpFileQuarantineSetting -Record $state.Record
}
