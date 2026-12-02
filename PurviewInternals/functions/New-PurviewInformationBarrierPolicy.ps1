function New-PurviewInformationBarrierPolicy {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [string]$AssignedSegment,

        [Parameter(Mandatory)]
        [string[]]$SegmentsBlocked,

        [bool]$ModerationAllowed = $false,

        [string]$TenantId,

        [switch]$PassThru
    )

    $parameters = [ordered]@{
        Name              = $Name
        AssignedSegment   = $AssignedSegment
        SegmentsBlocked   = @($SegmentsBlocked)
        State             = 'Active'
        ModerationAllowed = $ModerationAllowed
        Force             = 'true'
    }

    if ($PSCmdlet.ShouldProcess($Name, 'Create Purview Information Barriers policy')) {
        $response = Invoke-PurviewAdminApiCommand -CmdletName 'New-InformationBarrierPolicy' -RefererPath '/informationbarrier/policies' -ClientPage 'informationbarrierpoliciespurview@mip' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{
            'x-clientpkgversion' = '1.1.722.14'
            'x-servicetype'      = 'Ucc'
        }

        $errorMessage = Get-PurviewAdminApiErrorMessage -Response $response
        if (-not [string]::IsNullOrWhiteSpace($errorMessage)) {
            throw "Creating Information Barriers policy '$Name' failed. $errorMessage"
        }

        if ($PassThru) {
            return Get-PurviewInformationBarrierPolicy -TenantId $TenantId -Name $Name | Where-Object { $_.Name -eq $Name -or $_.DisplayName -eq $Name } | Select-Object -First 1
        }
    }
}
