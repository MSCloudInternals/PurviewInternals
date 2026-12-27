function Get-PurviewEndpointDlpUnallowedApplication {
    <#
    .SYNOPSIS
    Gets Endpoint DLP unallowed applications from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpUnallowedApplication -Name 'Archive utility'

    Returns matching Endpoint DLP unallowed applications for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$Executable,

        [string]$TenantId
    )

    $setting = Get-PurviewEndpointDlpSetting -TenantId $TenantId
    $output = foreach ($application in @($setting.UnallowedApps)) {
        [pscustomobject][ordered]@{
            Name       = if (-not [string]::IsNullOrWhiteSpace([string]$application.Name)) { [string]$application.Name } else { $null }
            Executable = if (-not [string]::IsNullOrWhiteSpace([string]$application.Executable)) { [string]$application.Executable } else { $null }
            Raw        = $application.Raw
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
