function Get-PurviewEndpointDlpUnallowedBrowser {
    <#
    .SYNOPSIS
    Gets Endpoint DLP unallowed browsers from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpUnallowedBrowser -Name 'Example browser'

    Returns matching Endpoint DLP unallowed browsers for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$Executable,

        [string]$TenantId
    )

    $setting = Get-PurviewEndpointDlpSetting -TenantId $TenantId
    $output = foreach ($browser in @($setting.UnallowedBrowsers)) {
        [pscustomobject][ordered]@{
            Name       = if (-not [string]::IsNullOrWhiteSpace([string]$browser.Name)) { [string]$browser.Name } else { $null }
            Executable = if (-not [string]::IsNullOrWhiteSpace([string]$browser.Executable)) { [string]$browser.Executable } else { $null }
            Raw        = $browser.Raw
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.Name -like $Name })
    }

    if (-not [string]::IsNullOrWhiteSpace($Executable)) {
        $output = @($output | Where-Object { $_.Executable -like $Executable })
    }

    return @($output)
}
