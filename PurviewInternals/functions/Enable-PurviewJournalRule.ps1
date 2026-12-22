function Enable-PurviewJournalRule {
    <#
    .SYNOPSIS
    Enables a Purview Exchange journal rule.

    .DESCRIPTION
    Runs Enable-JournalRule through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the Exchange journal rule.

    .PARAMETER InputObject
    A record or an unambiguous response envelope. Pipe individual records to process a collection.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.
    #>
    [CmdletBinding(DefaultParameterSetName = 'ByIdentity', SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ParameterSetName = 'ByIdentity')]
        [Alias('Name', 'Guid', 'ImmutableId', 'Id')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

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
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -PreferAssignedGuid -IncludeSourceField
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity -IncludeSourceField
        }

        foreach ($target in $identities) {
            $targetIdentity = $target.Identity
            $parameters = @{ Identity = $targetIdentity }
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Enable Purview Exchange journal rule')) {
                $change = @{
                    CmdletName             = 'Enable-JournalRule'
                    Parameters             = $parameters
                    RefererPath            = '/datalifecyclemanagement/exchange/journalrules'
                    ClientPage             = 'datalifecyclemanagementexchangejournalrules@datagovernance'
                    UseExchangeAdmin       = $true
                    TenantId               = $TenantId
                    ConnectionGuard        = $connectionGuard
                    PassThru               = $PassThru
                    ReadbackGetter         = {
                        param($Request)
                        Invoke-PurviewAdminApiCommand @Request -CmdletName 'Get-JournalRule' -PreserveJsonArray -ErrorAction Stop
                    }
                    VerifyReadbackName     = $true
                    AllowReadbackById      = $PSCmdlet.ParameterSetName -eq 'ByIdentity'
                    ReadbackInputName      = $target.Name
                    ReadbackIdentity       = $targetIdentity
                    ReadbackIdentitySource = $target.SourceField
                    ReadbackAssignedGuids  = $target.AssignedGuids
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
