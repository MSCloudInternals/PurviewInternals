function Remove-PurviewJournalRule {
    <#
    .SYNOPSIS
    Removes a Purview Exchange journal rule.

    .DESCRIPTION
    Runs Remove-JournalRule through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the Exchange journal rule.

    .PARAMETER InputObject
    A record or an unambiguous response envelope. Pipe individual records to process a collection.

    .EXAMPLE
    Remove-PurviewJournalRule -Identity 'Journal invoices' -WhatIf

    Previews removal of the journal rule without writing changes.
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
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'RuleId' -PreferAssignedGuid
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity
        }

        foreach ($target in $identities) {
            $parameters = @{ Identity = $target; Confirm = $false }
            if ($PSCmdlet.ShouldProcess($target, 'Remove Purview Exchange journal rule')) {
                $change = @{
                    CmdletName         = 'Remove-JournalRule'
                    Parameters         = $parameters
                    RefererPath        = '/datalifecyclemanagement/exchange/journalrules'
                    ClientPage         = 'datalifecyclemanagementexchangejournalrules@datagovernance'
                    UseExchangeAdmin   = $true
                    ResourceIdProperty = @('RuleId')
                    TenantId           = $TenantId
                    ConnectionGuard    = $connectionGuard
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
