function Set-PurviewJournalRule {
    <#
    .SYNOPSIS
    Updates a Purview Exchange journal rule.

    .DESCRIPTION
    Runs Set-JournalRule through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the Exchange journal rule.

    .PARAMETER Name
    The canonical name of the resource.

    .PARAMETER InputObject
    A record or an unambiguous response envelope. Pipe individual records to process a collection.

    .PARAMETER AdditionalParameters
    Extra parameters for Set-JournalRule. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    Set-PurviewJournalRule -Identity 'Journal invoices' -Enabled $true -WhatIf

    Previews the change to the journal rule without writing changes.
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

        [string]$JournalEmailAddress,

        [string]$Recipient,

        [ValidateSet('Global', 'Internal', 'External')]
        [string]$Scope,

        [Nullable[bool]]$Enabled,

        [hashtable]$AdditionalParameters,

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

        $updates = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ParameterMap @{ Name = 'Identity' }
        $updates.Remove('Identity')
        if ($updates.psbase.Count -eq 0) {
            throw 'Specify at least one update parameter.'
        }

        foreach ($target in $identities) {
            $targetIdentity = $target.Identity
            $parameters = $updates.Clone()
            $parameters.Identity = $targetIdentity
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Update Purview Exchange journal rule')) {
                $change = @{
                    CmdletName             = 'Set-JournalRule'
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
                    RequireCanonicalName   = $PSCmdlet.ParameterSetName -eq 'ByName'
                    ReadbackInputName      = if ($PSCmdlet.ParameterSetName -eq 'ByName') { $Name } else { $target.Name }
                    AllowReadbackById      = $PSCmdlet.ParameterSetName -eq 'ByIdentity'
                    ReadbackIdentity       = $targetIdentity
                    ReadbackIdentitySource = $target.SourceField
                    ReadbackAssignedGuids  = $target.AssignedGuids
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
