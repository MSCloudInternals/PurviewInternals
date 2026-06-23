function Start-PurviewInformationBarrierPolicyApplication {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
    param(
        [string]$TenantId
    )

    if ($PSCmdlet.ShouldProcess('Information Barriers policies', 'Start Purview Information Barriers policy application')) {
        $response = Invoke-PurviewAdminApiCommand -CmdletName 'Start-InformationBarrierPoliciesApplication' -RefererPath '/informationbarrier/applications' -ClientPage 'informationbarrierpolicyapplicationspurview@mip' -TenantId $TenantId -Parameters @{} -AdditionalHeaders @{
            'x-clientpkgversion' = '1.1.722.14'
            'x-servicetype'      = 'Ucc'
        }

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
