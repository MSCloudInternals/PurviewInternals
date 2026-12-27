function New-PurviewInformationBarrierPolicy {
    <#
    .SYNOPSIS
    Creates a Purview information barrier policy.

    .EXAMPLE
    New-PurviewInformationBarrierPolicy -Name 'Separate departments' -AssignedSegment 'Finance' -SegmentsBlocked 'Research' -WhatIf

    Previews creation of the information barrier policy without writing changes.
    #>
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

    $disconnectEpoch = $script:purviewDisconnectEpoch
    $connectionRevision = $script:purviewConnectionRevision
    if ($PSCmdlet.ShouldProcess($Name, 'Create Purview Information Barriers policy')) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $response = Invoke-PurviewAdminApiCommand -CmdletName 'New-InformationBarrierPolicy' -RefererPath '/informationbarrier/policies' -ClientPage 'informationbarrierpoliciespurview@mip' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{
            'x-clientpkgversion' = '1.1.722.14'
            'x-servicetype'      = 'Ucc'
        }

        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
        $errorMessage = Get-PurviewAdminApiErrorMessage -Response $response
        if (-not [string]::IsNullOrWhiteSpace($errorMessage)) {
            throw "Creating Information Barriers policy '$Name' failed. $errorMessage"
        }

        if ($PassThru) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            try {
                $record = Get-PurviewInformationBarrierPolicy -TenantId $TenantId -Name $Name | Where-Object { $_.Name -eq $Name -or $_.DisplayName -eq $Name } | Select-Object -First 1
            }
            catch {
                Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
                throw
            }
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            if ($null -ne $record) { return $record }
        }
    }
}
