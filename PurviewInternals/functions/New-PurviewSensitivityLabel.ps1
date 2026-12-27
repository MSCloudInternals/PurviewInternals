function New-PurviewSensitivityLabel {
    <#
    .SYNOPSIS
    Creates a Purview sensitivity label.

    .DESCRIPTION
    Runs New-Label through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.

    .PARAMETER AdditionalParameters
    Extra parameters for New-Label. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the verified record after the change.

    .EXAMPLE
    New-PurviewSensitivityLabel -Name 'Finance confidential' -DisplayName 'Finance confidential' -WhatIf

    Previews creation of the sensitivity label without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$DisplayName,

        [string]$Tooltip,

        [string]$Comment,

        [string]$ParentId,

        [Nullable[int]]$Priority,

        [string[]]$ContentType,

        [string]$LocaleSettings,

        [hashtable]$AdvancedSettings,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank sensitivity label name.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -JsonParameter @('LocaleSettings')

        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId
        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview sensitivity label')) {
            $change = @{
                CmdletName         = 'New-Label'
                Parameters         = $parameters
                RefererPath        = '/informationprotection/labels'
                ClientPage         = 'informationprotectionlabels@mip'
                TenantId           = $TenantId
                ConnectionGuard    = $connectionGuard
                PassThru           = $PassThru
                ReadbackCmdlet     = 'Get-Label'
                ReadbackIdentity   = $Name
                ResourceIdProperty = 'LabelId'
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
