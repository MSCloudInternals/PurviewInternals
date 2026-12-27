function Disable-PurviewJournalRule {
    <#
    .SYNOPSIS
    Disables a Purview Exchange journal rule.

    .DESCRIPTION
    Runs Disable-JournalRule through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the Exchange journal rule.

    .PARAMETER Name
    The canonical name of the Exchange journal rule.

    .PARAMETER InputObject
    A record or an unambiguous response envelope. Pipe individual records to process a collection.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    Disable-PurviewJournalRule -Identity 'Journal invoices' -WhatIf

    Previews disabling the journal rule without writing changes.
    #>
    [CmdletBinding(DefaultParameterSetName = 'ByIdentity', SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ParameterSetName = 'ByIdentity')]
        [Alias('Guid', 'ImmutableId', 'Id')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [Parameter(Mandatory, ParameterSetName = 'ByName')]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'ByInputObject')]
        [object]$InputObject,

        [string]$TenantId,

        [switch]$PassThru
    )

    begin {
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    }

    process {
        $identities = if ($PSCmdlet.ParameterSetName -eq 'ByInputObject') {
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'RuleId' -PreferAssignedGuid -IncludeSourceField
        }
        else {
            $directIdentity = if ($PSCmdlet.ParameterSetName -eq 'ByName') { $Name } else { $Identity }
            Resolve-PurviewCompliancePipelineIdentity -Identity $directIdentity -IncludeSourceField
        }

        foreach ($target in $identities) {
            $targetIdentity = $target.Identity
            $parameters = @{ Identity = $targetIdentity; Confirm = $false }
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Disable Purview Exchange journal rule')) {
                $change = @{
                    CmdletName             = 'Disable-JournalRule'
                    Parameters             = $parameters
                    RefererPath            = '/datalifecyclemanagement/exchange/journalrules'
                    ClientPage             = 'datalifecyclemanagementexchangejournalrules@datagovernance'
                    UseExchangeAdmin       = $true
                    ResourceIdProperty     = @('RuleId')
                    TenantId               = $TenantId
                    ConnectionGuard        = $connectionGuard
                    PassThru               = $PassThru
                    ReadbackGetter         = {
                        param($Request)
                        Invoke-PurviewAdminApiCommand @Request -CmdletName 'Get-JournalRule' -PreserveJsonArray -ErrorAction Stop
                    }
                    VerifyReadbackName     = $true
                    AllowReadbackById      = $PSCmdlet.ParameterSetName -eq 'ByIdentity'
                    RequireCanonicalName   = $PSCmdlet.ParameterSetName -eq 'ByName'
                    ReadbackInputName      = if ($PSCmdlet.ParameterSetName -eq 'ByName') { $Name } else { $target.Name }
                    ReadbackIdentity       = $targetIdentity
                    ReadbackIdentitySource = $target.SourceField
                    ReadbackAssignedGuids  = $target.AssignedGuids
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
