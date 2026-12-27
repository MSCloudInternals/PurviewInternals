function Remove-PurviewInformationBarrierPolicy {
    <#
    .SYNOPSIS
    Removes the specified information barrier policy from Purview.

    .EXAMPLE
    Remove-PurviewInformationBarrierPolicy -Identity 'Separate departments' -WhatIf

    Previews removal of the information barrier policy without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [Alias('PolicyId', 'Guid', 'ExoPolicyId')]
        [string]$Identity,

        [string]$TenantId
    )

    process {
        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $records = @(Get-PurviewInformationBarrierPolicy -TenantId $TenantId)
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $policy = Find-PurviewInformationBarrierRecord -Records $records -Identity $Identity -IdentityProperties @('PolicyId', 'Guid', 'ExoPolicyId', 'Identity') -RecordType 'policy'
        if ($policy.State -eq 'Active') {
            throw "Information Barriers policy '$($policy.DisplayName)' is Active. Call Disable-PurviewInformationBarrierPolicy first."
        }

        $policyIdentity = if (-not [string]::IsNullOrWhiteSpace([string]$policy.Guid)) {
            [string]$policy.Guid
        }
        elseif (-not [string]::IsNullOrWhiteSpace([string]$policy.ExoPolicyId)) {
            [string]$policy.ExoPolicyId
        }
        else {
            [string]$policy.PolicyId
        }

        if ($PSCmdlet.ShouldProcess($policy.DisplayName, 'Remove Purview Information Barriers policy')) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $response = Invoke-PurviewAdminApiCommand -CmdletName 'Remove-InformationBarrierPolicy' -RefererPath '/informationbarrier/policies' -ClientPage 'informationbarrierpoliciespurview@mip' -TenantId $TenantId -Parameters @{
                Identity = $policyIdentity
            } -AdditionalHeaders @{
                'x-clientpkgversion' = '1.1.722.14'
                'x-servicetype'      = 'Ucc'
            }

            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            $errorMessage = Get-PurviewAdminApiErrorMessage -Response $response
            if (-not [string]::IsNullOrWhiteSpace($errorMessage)) {
                throw "Removing Information Barriers policy '$($policy.DisplayName)' failed. $errorMessage"
            }
        }
    }
}
