function New-PurviewAdaptiveScope {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [string]$RawQuery,

        [string]$Description,

        [string]$LocationType = 'User',

        [string]$TenantId,

        [switch]$PassThru
    )

    $parameters = [ordered]@{
        Name         = $Name
        LocationType = $LocationType
        RawQuery     = $RawQuery
    }

    if ($PSBoundParameters.ContainsKey('Description')) {
        $parameters.Comment = $Description
    }

    if ($PSCmdlet.ShouldProcess($Name, 'Create Purview adaptive scope')) {
        $response = Invoke-PurviewAdminApiCommand -CmdletName 'New-AdaptiveScope' -RefererPath '/settings/adaptivescope' -ClientPage 'adaptivescope@permission' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{
            'x-clientpkgversion' = '1.1.722.14'
            'x-servicetype'      = 'Ucc'
        }

        $errorMessage = Get-PurviewAdminApiErrorMessage -Response $response
        if (-not [string]::IsNullOrWhiteSpace($errorMessage)) {
            throw "Creating adaptive scope '$Name' failed. $errorMessage"
        }

        if ($PassThru) {
            return Get-PurviewAdaptiveScope -TenantId $TenantId -Name $Name | Where-Object { $_.Name -eq $Name -or $_.DisplayName -eq $Name } | Select-Object -First 1
        }
    }
}
