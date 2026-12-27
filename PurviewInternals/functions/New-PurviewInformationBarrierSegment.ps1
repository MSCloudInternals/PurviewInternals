function New-PurviewInformationBarrierSegment {
    <#
    .SYNOPSIS
    Creates a Purview information barrier segment.

    .EXAMPLE
    New-PurviewInformationBarrierSegment -Name 'Finance' -UserGroupFilter 'Department -eq "Finance"' -WhatIf

    Previews creation of the information barrier segment without writing changes.
    #>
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

    $disconnectEpoch = $script:purviewDisconnectEpoch
    $connectionRevision = $script:purviewConnectionRevision
    if ($PSCmdlet.ShouldProcess($Name, 'Create Purview Information Barriers segment')) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $response = Invoke-PurviewAdminApiCommand -CmdletName 'New-OrganizationSegment' -RefererPath '/informationbarrier/segments' -ClientPage 'informationbarriersegmentspurview@mip' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{
            'x-clientpkgversion' = '1.1.722.14'
            'x-servicetype'      = 'Ucc'
        }

        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
        $errorMessage = Get-PurviewAdminApiErrorMessage -Response $response
        if (-not [string]::IsNullOrWhiteSpace($errorMessage)) {
            throw "Creating Information Barriers segment '$Name' failed. $errorMessage"
        }

        if ($PassThru) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            try {
                $record = Get-PurviewInformationBarrierSegment -TenantId $TenantId -Name $Name | Where-Object { $_.Name -eq $Name -or $_.DisplayName -eq $Name } | Select-Object -First 1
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
