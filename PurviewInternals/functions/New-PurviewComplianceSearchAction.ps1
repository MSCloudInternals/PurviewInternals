function New-PurviewComplianceSearchAction {
    <#
    .SYNOPSIS
    Creates a Purview compliance search action.

    .DESCRIPTION
    Runs New-ComplianceSearchAction through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER AdditionalParameters
    Extra parameters for New-ComplianceSearchAction. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    New-PurviewComplianceSearchAction -SearchName 'Invoice review' -Action Purge -PurgeType SoftDelete -WhatIf

    Shows the search and deletion mode without submitting a purge.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$SearchName,

        [Parameter(Mandatory)]
        [ValidateSet('Preview', 'Export', 'Purge')]
        [string]$Action,

        [ValidateSet('SoftDelete', 'HardDelete')]
        [string]$PurgeType,

        [string]$Format,

        [string]$Scope,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($SearchName)) {
            throw 'Specify a nonblank compliance search name.'
        }
        if ($PSBoundParameters.ContainsKey('PurgeType') -and $Action -ne 'Purge') {
            throw '-PurgeType is only allowed with -Action Purge.'
        }

        $actionSwitch = @('Preview', 'Export', 'Purge').Where({ $_ -eq $Action }, 'First')[0]
        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ReservedParameter @('Preview', 'Export', 'Purge')
        $parameters.Remove('Action')
        $parameters[$actionSwitch] = $true
        $actionName = "${SearchName}_$actionSwitch"
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant

        $operation = 'Create Purview compliance search action'
        if ($actionSwitch -eq 'Purge') {
            $operation += if ($PurgeType) { " ($PurgeType)" } else { ' (service default purge type)' }
        }
        if ($PSCmdlet.ShouldProcess($actionName, $operation)) {
            $change = @{
                CmdletName           = 'New-ComplianceSearchAction'
                Parameters           = $parameters
                RefererPath          = '/ediscovery'
                ClientPage           = 'ediscovery@scc'
                TenantId             = $TenantId
                ConnectionGuard      = $connectionGuard
                PassThru             = $PassThru
                ReadbackGetter       = 'Get-PurviewComplianceSearchAction'
                ReadbackIdentity     = $actionName
                ResourceIdProperty   = 'ActionId'
                ReadbackFilter       = @{ SearchName = $SearchName; Action = $actionSwitch }
                ExpectedTextFields   = @{ SearchName = $SearchName; Action = $actionSwitch; ActionType = $actionSwitch }
                MatchNamedIdentity   = $true
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
