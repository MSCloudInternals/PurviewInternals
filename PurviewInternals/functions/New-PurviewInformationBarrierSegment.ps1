function New-PurviewInformationBarrierSegment {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [string]$UserGroupFilter,

        [string]$TenantId,

        [switch]$PassThru
    )

    $parameters = [ordered]@{
        Name            = $Name
        UserGroupFilter = $UserGroupFilter
    }

    if ($PSCmdlet.ShouldProcess($Name, 'Create Purview Information Barriers segment')) {
        $response = Invoke-PurviewAdminApiCommand -CmdletName 'New-OrganizationSegment' -RefererPath '/informationbarrier/segments' -ClientPage 'informationbarriersegmentspurview@mip' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{
            'x-clientpkgversion' = '1.1.722.14'
            'x-servicetype'      = 'Ucc'
        }

        $errorMessage = Get-PurviewAdminApiErrorMessage -Response $response
        if (-not [string]::IsNullOrWhiteSpace($errorMessage)) {
            throw "Creating Information Barriers segment '$Name' failed. $errorMessage"
        }

        if ($PassThru) {
            return Get-PurviewInformationBarrierSegment -TenantId $TenantId -Name $Name | Where-Object { $_.Name -eq $Name -or $_.DisplayName -eq $Name } | Select-Object -First 1
        }
    }
}
