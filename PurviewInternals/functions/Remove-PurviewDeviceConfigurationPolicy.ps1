function Remove-PurviewDeviceConfigurationPolicy {
    <#
    .SYNOPSIS
    Removes a Purview device configuration policy.

    .DESCRIPTION
    Runs Remove-DeviceConfigurationPolicy through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the device configuration policy.

    .PARAMETER Name
    The canonical name of the resource.

    .PARAMETER InputObject
    A record, a native collection of records, or an unambiguous response envelope.
    You can also pipe individual records.

    .EXAMPLE
    Remove-PurviewDeviceConfigurationPolicy -Identity 'Managed laptops' -WhatIf

    Previews removal of the device configuration policy without writing changes.
    #>
    [CmdletBinding(DefaultParameterSetName = 'ByIdentity', SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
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

        [string]$TenantId
    )

    begin {
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    }

    process {
        $identities = if ($PSCmdlet.ParameterSetName -eq 'ByInputObject') {
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -PreferAssignedGuid -ValidateRecordIdentity -IncludeSourceField
        }
        else {
            $directIdentity = if ($PSCmdlet.ParameterSetName -eq 'ByName') { $Name } else { $Identity }
            Resolve-PurviewCompliancePipelineIdentity -Identity $directIdentity -IncludeSourceField
        }

        foreach ($target in $identities) {
            $parameters = @{ Identity = $target.Identity; Confirm = $false }
            if ($PSCmdlet.ShouldProcess($target.Identity, 'Remove Purview device configuration policy')) {
                $change = @{
                    CmdletName                     = 'Remove-DeviceConfigurationPolicy'
                    Parameters                     = $parameters
                    RefererPath                    = '/informationprotection'
                    ClientPage                     = 'InformationProtection'
                    TenantId                       = $TenantId
                    ConnectionGuard                = $connectionGuard
                    RequireCanonicalName           = $PSCmdlet.ParameterSetName -eq 'ByName'
                    ReadbackIdentity               = $target.Identity
                    ReadbackInputName              = if ($PSCmdlet.ParameterSetName -ne 'ByIdentity') { $target.Name }
                    ReadbackAssignedGuids          = $target.AssignedGuids
                    RequireVerifiedAcknowledgement = $true
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
