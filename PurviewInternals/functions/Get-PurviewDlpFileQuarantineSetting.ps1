function Get-PurviewDlpFileQuarantineSetting {
    <#
    .SYNOPSIS
    Gets DLP file quarantine settings from Purview.

    .EXAMPLE
    Get-PurviewDlpFileQuarantineSetting

    Shows the quarantine location and message before an update.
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
