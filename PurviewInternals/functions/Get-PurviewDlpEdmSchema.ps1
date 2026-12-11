function Get-PurviewDlpEdmSchema {
    <#
    .SYNOPSIS
        Reads the directory response for DLP Exact Data Match schemas.
    .DESCRIPTION
        Issues one directory GET and returns the response envelope through the standard proxy decoder.
        Inspect ResultData and the accompanying service metadata directly. Historical portal captures
        showed null ResultData. Populated structure, status meanings, and continuation are unverified.
    .PARAMETER TenantId
        Tenant for the read. Defaults to the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetDlpEdmSchemas' -TenantId $TenantId -AllowUnstable
}
