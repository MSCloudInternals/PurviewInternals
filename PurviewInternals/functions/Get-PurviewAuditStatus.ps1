function Get-PurviewAuditStatus {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [string]$TenantId
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetAuditEnabled' -Headers (Get-PurviewPageHeader -Page 'Audit' -TenantId $TenantId) -TenantId $TenantId -ErrorAction Stop
    if ($response -is [bool]) {
        return $response
    }

    $enabled = $false
    if ($response -is [string] -and [bool]::TryParse($response, [ref]$enabled)) {
        return $enabled
    }

    $ErrorActionPreference = 'Stop'
    throw [System.Management.Automation.ErrorRecord]::new(
        [System.IO.InvalidDataException]::new('Purview did not return a usable audit enabled status.'),
        'PurviewAuditStatusResponseInvalid', 'InvalidData', $null
    )
}
