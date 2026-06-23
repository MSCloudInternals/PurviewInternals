function Disable-PurviewInformationBarrierPolicy {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [Alias('PolicyId', 'Guid', 'ExoPolicyId')]
        [string]$Identity,

        [string]$TenantId,

        [switch]$PassThru
    )

    $policy = Find-PurviewInformationBarrierRecord -Records @(Get-PurviewInformationBarrierPolicy -TenantId $TenantId) -Identity $Identity -IdentityProperties @('PolicyId', 'Guid', 'ExoPolicyId', 'Identity') -RecordType 'policy'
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
        $response = Invoke-PurviewAdminApiCommand -CmdletName 'Set-InformationBarrierPolicy' -RefererPath '/informationbarrier/policies' -ClientPage 'informationbarrierpoliciespurview@mip' -TenantId $TenantId -Parameters @{
            Identity = $policyIdentity
            State    = 'Inactive'
            Force    = 'true'
        } -AdditionalHeaders @{
            'x-clientpkgversion' = '1.1.722.14'
            'x-servicetype'      = 'Ucc'
        }

        $errorMessage = Get-PurviewAdminApiErrorMessage -Response $response
        if (-not [string]::IsNullOrWhiteSpace($errorMessage)) {
            throw "Disabling Information Barriers policy '$($policy.DisplayName)' failed. $errorMessage"
        }
    }

    if ($PassThru) {
        return Find-PurviewInformationBarrierRecord -Records @(Get-PurviewInformationBarrierPolicy -TenantId $TenantId) -Identity $policyIdentity -IdentityProperties @('PolicyId', 'Guid', 'ExoPolicyId', 'Identity') -RecordType 'policy'
    }
}
