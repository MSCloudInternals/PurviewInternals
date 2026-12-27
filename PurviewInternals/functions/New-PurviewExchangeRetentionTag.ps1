function New-PurviewExchangeRetentionTag {
    <#
    .SYNOPSIS
    Creates an Exchange retention tag.

    .DESCRIPTION
    Runs New-RetentionPolicyTag through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER AdditionalParameters
    Extra parameters for New-RetentionPolicyTag. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    New-PurviewExchangeRetentionTag -Name 'Finance archive' -Type 'Personal' -AgeLimitForRetention 365 -RetentionEnabled $true -WhatIf

    Previews creation of the Exchange retention tag without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [Parameter(Mandatory)]
        [ValidateSet('All', 'Personal', 'Inbox', 'DeletedItems', 'SentItems', 'JunkEmail', 'Drafts', 'RssSubscriptions', 'SyncIssues', 'ConversationHistory', 'RecoverableItems', 'Calendar', 'Tasks', 'Notes', 'Journal', 'Archive')]
        [string]$Type,

        [Nullable[bool]]$RetentionEnabled,

        [string]$AgeLimitForRetention,

        [ValidateSet('DeleteAndAllowRecovery', 'PermanentlyDelete', 'MoveToArchive', 'MoveToDeletedItems', 'MarkAsPastRetentionLimit')]
        [string]$RetentionAction,

        [string]$Comment,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank Exchange retention tag name.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant

        if ($PSCmdlet.ShouldProcess($Name, 'Create Exchange retention tag')) {
            $change = @{
                CmdletName           = 'New-RetentionPolicyTag'
                Parameters           = $parameters
                RefererPath          = '/datalifecyclemanagement/exchange/retentiontags'
                ClientPage           = 'datalifecyclemanagementexchangeretentiontags@datagovernance'
                UseExchangeAdmin     = $true
                TenantId             = $TenantId
                ConnectionGuard      = $connectionGuard
                PassThru             = $PassThru
                ReadbackGetter       = 'Get-PurviewExchangeRetentionTag'
                VerifyReadbackName   = $true
                ReadbackIdentity     = $Name
                ResourceIdProperty   = 'ExchangeObjectId'
                RequireCanonicalName = $true
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
