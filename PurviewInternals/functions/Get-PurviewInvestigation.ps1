function Get-PurviewInvestigation {
    <#
    .SYNOPSIS
    Gets investigations from Purview.

    .EXAMPLE
    Get-PurviewInvestigation -Name 'Unusual downloads'

    Returns matching investigations for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$TenantId
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetInvestigation' -TenantId $TenantId -Headers (Get-PurviewPageHeader -Page 'Dsi' -TenantId $TenantId)
    $investigations = @($response.value)

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $investigations = @(
            $investigations | Where-Object {
                $_.Name -like $Name -or
                $_.DisplayName -like $Name -or
                $_.Title -like $Name -or
                $_.InvestigationName -like $Name -or
                $_.Id -like $Name
            }
        )
    }

    return $investigations
}
