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

        $isRule = $readbackCmdlet -eq 'Get-DlpComplianceRule'
        $idProperty = if ($isRule) { 'RuleId' } else { 'PolicyId' }
        $stableProperties = @($idProperty, 'Guid', 'ImmutableId', 'ExchangeObjectId')
        $writeRecords = @($response) + @($response.value)
        $writeIdentifiers = @{}
        foreach ($property in $stableProperties) {
            $identifiers = @(
                foreach ($writeRecord in $writeRecords) {
                    if (-not [string]::IsNullOrWhiteSpace([string]$writeRecord.$property)) {
                        [string]$writeRecord.$property
                    }
                }
            )
            if ($identifiers.Count) {
                $writeIdentifiers[$property] = $identifiers
            }
        }

        $stableRecords = [Collections.Generic.List[object]]::new()
        $identityRecords = @(
            foreach ($record in $readback.value) {
                if ($isRule -and -not (Test-PurviewDlpRulePolicy -Rule $record -Policy $ReadbackPolicy -WriteRecords $writeRecords)) {
                    continue
                }

                $stableMatch = $null
                foreach ($property in $writeIdentifiers.Keys) {
                    $actual = [string]$record.$property
                    if ([string]::IsNullOrWhiteSpace($actual)) {
                        continue
                    }
                    $differences = $writeIdentifiers[$property] | Where-Object {
                        -not [string]::Equals($_, $actual, [StringComparison]::OrdinalIgnoreCase)
                    }
                    $stableMatch = -not $differences
                    if (-not $stableMatch) {
                        break
                    }
                }
                if ($stableMatch) {
                    $stableRecords.Add($record)
                }
                elseif ($null -eq $stableMatch) {
                    $identityValues = @($record.Name)
                    if ($CmdletName -like 'Set-*') {
                        $identityValues += @($record.$idProperty, $record.Guid, $record.ImmutableId,
                            $record.ExchangeObjectId, $record.Id, $record.Identity)
                    }
                    if (Test-PurviewDlpIdentifier -Values $identityValues -Target $ReadbackIdentity) {
                        $record
                    }
                }
            }
        )
        $verifiedRecords = if ($stableRecords.Count) { ,$stableRecords } else { ,$identityRecords }
        if ($verifiedRecords.Count -ne 1) {
            throw $readbackFailure
        }
        return $verifiedRecords[0]
    }
}
