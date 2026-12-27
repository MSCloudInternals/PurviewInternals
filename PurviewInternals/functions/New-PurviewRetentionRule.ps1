function New-PurviewRetentionRule {
    <#
    .SYNOPSIS
    Creates a Purview retention rule.

    .DESCRIPTION
    Runs New-RetentionComplianceRule through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.

    .PARAMETER AdditionalParameters
    Extra parameters for New-RetentionComplianceRule. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the verified record after the change.

    .EXAMPLE
    New-PurviewRetentionRule -Name 'Finance retention rule' -Policy 'Finance retention' -RetentionDuration 365 -RetentionComplianceAction Keep -WhatIf

    Previews creation of the retention rule without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Policy,

        [string]$Comment,

        [string]$RetentionDuration,

        [ValidateSet('Keep', 'Delete', 'KeepAndDelete')]
        [string]$RetentionComplianceAction,

        [ValidateSet('CreationAgeInDays', 'ModificationAgeInDays', 'TaggedAgeInDays')]
        [string]$ExpirationDateOption,

        [string]$PublishComplianceTag,

        [Nullable[bool]]$Disabled,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank retention rule name.'
        }

        if ([string]::IsNullOrWhiteSpace($Policy)) {
            throw 'Specify a nonblank retention policy identity.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters

        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId
        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview retention rule')) {
            $change = @{
                CmdletName         = 'New-RetentionComplianceRule'
                Parameters         = $parameters
                RefererPath        = '/datalifecyclemanagement/microsoft365/retentionpolicies'
                ClientPage         = 'datalifecyclemanagementretentionpolicies@mip'
                TenantId           = $TenantId
                ConnectionGuard    = $connectionGuard
                PassThru           = $PassThru
                ReadbackCmdlet     = 'Get-RetentionComplianceRule'
                ExpectedPolicy     = $Policy
                PolicyOwnedRule    = $true
                ReadbackIdentity   = $Name
                ResourceIdProperty = 'RuleId'
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
