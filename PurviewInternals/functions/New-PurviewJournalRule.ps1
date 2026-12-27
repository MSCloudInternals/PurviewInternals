function New-PurviewJournalRule {
    <#
    .SYNOPSIS
    Creates a Purview Exchange journal rule.

    .DESCRIPTION
    Runs New-JournalRule through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER AdditionalParameters
    Extra parameters for New-JournalRule. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    New-PurviewJournalRule -Name 'Journal invoices' -JournalEmailAddress 'archive@example.net' -WhatIf

    Previews creation of the journal rule without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$JournalEmailAddress,

        [string]$Recipient,

        [ValidateSet('Global', 'Internal', 'External')]
        [string]$Scope,

        [Nullable[bool]]$Enabled,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank Exchange journal rule name.'
        }

        if ([string]::IsNullOrWhiteSpace($JournalEmailAddress)) {
            throw 'Specify a nonblank journal email address.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant

        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview Exchange journal rule')) {
            $change = @{
                CmdletName           = 'New-JournalRule'
                Parameters           = $parameters
                RefererPath          = '/datalifecyclemanagement/exchange/journalrules'
                ClientPage           = 'datalifecyclemanagementexchangejournalrules@datagovernance'
                UseExchangeAdmin     = $true
                ResourceIdProperty   = @('RuleId')
                TenantId             = $TenantId
                ConnectionGuard      = $connectionGuard
                PassThru             = $PassThru
                ReadbackGetter       = {
                    param($Request)
                    Invoke-PurviewAdminApiCommand @Request -CmdletName 'Get-JournalRule' -PreserveJsonArray -ErrorAction Stop
                }
                VerifyReadbackName   = $true
                ReadbackIdentity     = $Name
                RequireCanonicalName = $true
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
