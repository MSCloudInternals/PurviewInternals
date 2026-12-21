function Invoke-PurviewDlpComplianceChange {
    param(
        [string]$CmdletName,

        [hashtable]$Parameters,

        [string]$TenantId,

        [hashtable]$ConnectionGuard,

        [switch]$PassThru,

        [string]$ReadbackPolicy
    )

    $adminRequest = @{
        RefererPath       = '/datalossprevention/policies'
        ClientPage        = 'datalosspreventionpolicies@mip'
        TenantId          = $TenantId
        AdditionalHeaders = @{
            'x-clientpkgversion' = '1.1.722.14'
            'x-servicetype'      = 'Ucc'
        }
    }

    Assert-PurviewConnectionNotDisconnected @ConnectionGuard
    $response = Invoke-PurviewAdminApiCommand @adminRequest -CmdletName $CmdletName -Parameters $Parameters
    Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch

    if ((Get-PurviewAdminApiErrorMessage -Response $response) -or $response.ResultStatus -in 'Failed', 'Failure', 'Error') {
        # Service error details can include request data.
        throw "Purview reported that $CmdletName failed."
    }

    if ($PassThru) {
        $readbackParameters = if ($ReadbackPolicy) {
            @{ Policy = $ReadbackPolicy }
        }
        else {
            @{ Identity = $Parameters.Identity ?? $Parameters.Name }
        }
        $readbackCmdlet = $CmdletName -replace '^[^-]+-', 'Get-'

        Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch
        try {
            $readback = Invoke-PurviewAdminApiCommand @adminRequest -CmdletName $readbackCmdlet -Parameters $readbackParameters
        }
        catch {
            Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch
            throw "Purview could not complete $readbackCmdlet during readback after $CmdletName. Check the affected record before retrying."
        }
        Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch

        if ((Get-PurviewAdminApiErrorMessage -Response $readback) -or $readback.ResultStatus -in 'Failed', 'Failure', 'Error') {
            throw "Purview reported that $readbackCmdlet failed during readback after $CmdletName."
        }

        if ($ReadbackPolicy) {
            return $readback.value | Where-Object { @($_.Name, $_.DisplayName) -contains $Parameters.Name }
        }
        return $readback.value
    }
}
