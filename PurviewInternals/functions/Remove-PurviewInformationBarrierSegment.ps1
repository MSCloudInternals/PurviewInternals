function Remove-PurviewInformationBarrierSegment {
    <#
    .SYNOPSIS
    Removes the specified information barrier segment from Purview.

    .EXAMPLE
    Remove-PurviewInformationBarrierSegment -Identity 'Finance' -WhatIf

    Previews removal of the information barrier segment without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [Alias('SegmentId', 'Guid', 'ExoSegmentId')]
        [string]$Identity,

        [string]$TenantId
    )

    process {
        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $records = @(Get-PurviewInformationBarrierSegment -TenantId $TenantId)
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $segment = Find-PurviewInformationBarrierRecord -Records $records -Identity $Identity -IdentityProperties @('SegmentId', 'Guid', 'ExoSegmentId', 'Identity') -RecordType 'segment'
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
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $response = Invoke-PurviewAdminApiCommand -CmdletName 'Remove-OrganizationSegment' -RefererPath '/informationbarrier/segments' -ClientPage 'informationbarriersegmentspurview@mip' -TenantId $TenantId -Parameters @{
                Identity = $segmentIdentity
            } -AdditionalHeaders @{
                'x-clientpkgversion' = '1.1.722.14'
                'x-servicetype'      = 'Ucc'
            }

            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            $errorMessage = Get-PurviewAdminApiErrorMessage -Response $response
            if (-not [string]::IsNullOrWhiteSpace($errorMessage)) {
                throw "Removing Information Barriers segment '$($segment.DisplayName)' failed. $errorMessage"
            }
        }
    }
}
