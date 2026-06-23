function Remove-PurviewInformationBarrierSegment {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [Alias('SegmentId', 'Guid', 'ExoSegmentId')]
        [string]$Identity,

        [string]$TenantId
    )

    $segment = Find-PurviewInformationBarrierRecord -Records @(Get-PurviewInformationBarrierSegment -TenantId $TenantId) -Identity $Identity -IdentityProperties @('SegmentId', 'Guid', 'ExoSegmentId', 'Identity') -RecordType 'segment'
    $segmentIdentity = if (-not [string]::IsNullOrWhiteSpace([string]$segment.Guid)) {
        [string]$segment.Guid
    }
    elseif (-not [string]::IsNullOrWhiteSpace([string]$segment.ExoSegmentId)) {
        [string]$segment.ExoSegmentId
    }
    else {
        [string]$segment.SegmentId
    }

    if ($PSCmdlet.ShouldProcess($segment.DisplayName, 'Remove Purview Information Barriers segment')) {
        $response = Invoke-PurviewAdminApiCommand -CmdletName 'Remove-OrganizationSegment' -RefererPath '/informationbarrier/segments' -ClientPage 'informationbarriersegmentspurview@mip' -TenantId $TenantId -Parameters @{
            Identity = $segmentIdentity
        } -AdditionalHeaders @{
            'x-clientpkgversion' = '1.1.722.14'
            'x-servicetype'      = 'Ucc'
        }

        $errorMessage = Get-PurviewAdminApiErrorMessage -Response $response
        if (-not [string]::IsNullOrWhiteSpace($errorMessage)) {
            throw "Removing Information Barriers segment '$($segment.DisplayName)' failed. $errorMessage"
        }
    }
}
