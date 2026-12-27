function Disable-PurviewInformationBarrierPolicy {
    <#
    .SYNOPSIS
    Disables the selected information barrier policy.

    .EXAMPLE
    Disable-PurviewInformationBarrierPolicy -Identity 'Separate departments' -WhatIf

    Previews disabling the information barrier policy without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [Alias('PolicyId', 'Guid', 'ExoPolicyId')]
        [string]$Identity,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $records = @(Get-PurviewInformationBarrierPolicy -TenantId $TenantId)
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $policy = Find-PurviewInformationBarrierRecord -Records $records -Identity $Identity -IdentityProperties @('PolicyId', 'Guid', 'ExoPolicyId', 'Identity') -RecordType 'policy'
        $policyIdentity = if (-not [string]::IsNullOrWhiteSpace([string]$policy.Guid)) {
            [string]$policy.Guid
        }
        elseif (-not [string]::IsNullOrWhiteSpace([string]$policy.ExoPolicyId)) {
            [string]$policy.ExoPolicyId
        }
        else {
            [string]$policy.PolicyId
        }

        if ($policy.State -eq 'Inactive') {
            if ($PassThru) {
                return $policy
            }

            return
        }

        if ($PSCmdlet.ShouldProcess($policy.DisplayName, 'Disable Purview Information Barriers policy')) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $response = Invoke-PurviewAdminApiCommand -CmdletName 'Set-InformationBarrierPolicy' -RefererPath '/informationbarrier/policies' -ClientPage 'informationbarrierpoliciespurview@mip' -TenantId $TenantId -Parameters @{
                Identity = $policyIdentity
                State    = 'Inactive'
                Force    = 'true'
            } -AdditionalHeaders @{
                'x-clientpkgversion' = '1.1.722.14'
                'x-servicetype'      = 'Ucc'
            }

            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            $errorMessage = Get-PurviewAdminApiErrorMessage -Response $response
            if (-not [string]::IsNullOrWhiteSpace($errorMessage)) {
                throw "Disabling Information Barriers policy '$($policy.DisplayName)' failed. $errorMessage"
            }
        }

        if ($PassThru) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $records = @(Get-PurviewInformationBarrierPolicy -TenantId $TenantId)
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            return Find-PurviewInformationBarrierRecord -Records $records -Identity $policyIdentity -IdentityProperties @('PolicyId', 'Guid', 'ExoPolicyId', 'Identity') -RecordType 'policy'
        }
    }
}
