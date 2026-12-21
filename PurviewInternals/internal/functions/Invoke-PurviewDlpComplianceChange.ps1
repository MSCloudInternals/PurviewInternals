function Invoke-PurviewDlpComplianceChange {
    param(
        [string]$CmdletName,

        [hashtable]$Parameters,

        [string]$TenantId,

        [hashtable]$ConnectionGuard,

        [switch]$PassThru,

        [string]$ReadbackIdentity,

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
            @{ Identity = $ReadbackIdentity }
        }
        $readbackFailure = "$CmdletName completed, but PassThru could not confirm a unique record."
        $readbackCmdlet = $CmdletName -replace '^[^-]+-', 'Get-'

        Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch
        try {
            $readback = Invoke-PurviewAdminApiCommand @adminRequest -CmdletName $readbackCmdlet -Parameters $readbackParameters
        }
        catch {
            Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch
            Remove-PurviewRequestErrorRecord -Record $_
            throw $readbackFailure
        }
        Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch

        if ((Get-PurviewAdminApiErrorMessage -Response $readback) -or $readback.ResultStatus -in 'Failed', 'Failure', 'Error') {
            throw $readbackFailure
        }

        $verifiedRecords = @($readback.value | Where-Object {
            $identityValues = @($_.Name)
            if ($CmdletName -like 'Set-*') {
                $identityValues += @($_.Identity, $_.Guid, $_.ExchangeObjectId, $_.ImmutableId, $_.Id, $_.PolicyId, $_.RuleId)
            }
            Test-PurviewDlpIdentifier -Values $identityValues -Target $ReadbackIdentity
        })
        if ($verifiedRecords.Count -ne 1) {
            throw $readbackFailure
        }
        return $verifiedRecords[0]
    }
}
