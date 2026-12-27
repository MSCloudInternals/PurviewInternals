function Remove-PurviewExchangeRetentionPolicy {
    <#
    .SYNOPSIS
    Removes an Exchange retention policy.

    .DESCRIPTION
    Runs Remove-RetentionPolicy through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the Exchange retention policy.

    .PARAMETER InputObject
    A record or an unambiguous response envelope. Pipe individual records to process a collection.

    .EXAMPLE
    Remove-PurviewExchangeRetentionPolicy -Identity 'Mailbox archive' -WhatIf

    Previews removal of the Exchange retention policy without writing changes.
    #>
    [CmdletBinding(DefaultParameterSetName = 'ByIdentity', SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ParameterSetName = 'ByIdentity')]
        [Alias('Name', 'Guid', 'ImmutableId', 'Id')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'ByInputObject')]
        [object]$InputObject,

        [string]$TenantId
    )

    begin {
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    }

    process {
        $identities = if ($PSCmdlet.ParameterSetName -eq 'ByInputObject') {
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'ExchangeObjectId' -PreferAssignedGuid
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity
        }

        foreach ($target in $identities) {
            $parameters = @{ Identity = $target; Confirm = $false }
            if ($PSCmdlet.ShouldProcess($target, 'Remove Exchange retention policy')) {
                $change = @{
                    CmdletName         = 'Remove-RetentionPolicy'
                    Parameters         = $parameters
                    RefererPath        = '/datalifecyclemanagement/exchange/retentionpolicies'
                    ClientPage         = 'datalifecyclemanagementexchangeretentionpolicies@datagovernance'
                    UseExchangeAdmin   = $true
                    TenantId           = $TenantId
                    ConnectionGuard    = $connectionGuard
                    ResourceIdProperty = 'ExchangeObjectId'
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
