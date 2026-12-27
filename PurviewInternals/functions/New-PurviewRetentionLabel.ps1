function New-PurviewRetentionLabel {
    <#
    .SYNOPSIS
    Creates a Purview retention label.

    .DESCRIPTION
    Runs New-ComplianceTag through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.

    .PARAMETER AdditionalParameters
    Extra parameters for New-ComplianceTag. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the verified record after the change.

    .EXAMPLE
    New-PurviewRetentionLabel -Name 'Invoices' -WhatIf

    Previews creation of the retention label without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [string]$Comment,

        [string]$Notes,

        [string]$RetentionDuration,

        [ValidateSet('Keep', 'Delete', 'KeepAndDelete', 'Tag')]
        [string]$RetentionAction,

        [ValidateSet('CreationAgeInDays', 'ModificationAgeInDays', 'EventAgeInDays', 'TaggedAgeInDays')]
        [string]$RetentionType,

        [Nullable[bool]]$IsRecordLabel,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank retention label name.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters

        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId
        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview retention label')) {
            $change = @{
                CmdletName         = 'New-ComplianceTag'
                Parameters         = $parameters
                RefererPath        = '/datalifecyclemanagement/microsoft365/labels'
                ClientPage         = 'datalifecyclemanagementlabels@mip'
                TenantId           = $TenantId
                ConnectionGuard    = $connectionGuard
                PassThru           = $PassThru
                ReadbackCmdlet     = 'Get-ComplianceTag'
                ReadbackIdentity   = $Name
                ResourceIdProperty = 'TagId', 'ComplianceTagId', 'LabelId'
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
