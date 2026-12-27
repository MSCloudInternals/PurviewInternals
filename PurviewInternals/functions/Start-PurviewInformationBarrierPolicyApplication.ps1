function Start-PurviewInformationBarrierPolicyApplication {
    <#
    .SYNOPSIS
    Starts applying information barrier policies.

    .EXAMPLE
    Start-PurviewInformationBarrierPolicyApplication -WhatIf

    Previews starting the information barrier policy application without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
    param(
        [string]$TenantId
    )

    $disconnectEpoch = $script:purviewDisconnectEpoch
    $connectionRevision = $script:purviewConnectionRevision
    if ($PSCmdlet.ShouldProcess('Information Barriers policies', 'Start Purview Information Barriers policy application')) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $response = Invoke-PurviewAdminApiCommand -CmdletName 'Start-InformationBarrierPoliciesApplication' -RefererPath '/informationbarrier/applications' -ClientPage 'informationbarrierpolicyapplicationspurview@mip' -TenantId $TenantId -Parameters @{} -AdditionalHeaders @{
            'x-clientpkgversion' = '1.1.722.14'
            'x-servicetype'      = 'Ucc'
        }

        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
        $errorMessage = Get-PurviewAdminApiErrorMessage -Response $response
        if (-not [string]::IsNullOrWhiteSpace($errorMessage)) {
            if ($errorMessage -match 'FrequentApplyJobSubmissionException') {
                throw 'Information Barriers policy application was throttled by the service. Wait before submitting another apply request.'
            }

            if ($errorMessage -match 'AsymmetricPoliciesWithNoPolicySegmentException') {
                throw 'Information Barriers policy application requires symmetric policies for each blocked segment pair before apply can run.'
            }

            throw "Starting Information Barriers policy application failed. $errorMessage"
        }
    }
}
