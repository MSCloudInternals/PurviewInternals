function Set-PurviewDeviceTenantPolicy {
    <#
    .SYNOPSIS
    Updates a Purview device tenant policy.

    .DESCRIPTION
    Runs Set-DeviceTenantPolicy through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the device tenant policy.

    .PARAMETER Name
    The canonical name of the resource.

    .PARAMETER InputObject
    A record, a native collection of records, or an unambiguous response envelope.
    You can also pipe individual records.

    .PARAMETER AdditionalParameters
    Extra parameters for Set-DeviceTenantPolicy. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    Set-PurviewDeviceTenantPolicy -Identity 'Corporate devices' -Comment 'Reviewed by Finance' -WhatIf

    Previews the change to the device tenant policy without writing changes.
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

        [string]$Comment,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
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

        $updates = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ParameterMap @{ Name = 'Identity' } -ReservedParameter 'ExchangeObjectId'
        $updates.Remove('Identity')
        if ($updates.psbase.Count -eq 0) {
            throw 'Specify at least one update parameter.'
        }

        foreach ($target in $identities) {
            $targetIdentity = $target.Identity
            $parameters = $updates.Clone()
            $parameters.Identity = $targetIdentity
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Update Purview device tenant policy')) {
                $change = @{
                    CmdletName                     = 'Set-DeviceTenantPolicy'
                    Parameters                     = $parameters
                    RefererPath                    = '/informationprotection'
                    ClientPage                     = 'InformationProtection'
                    TenantId                       = $TenantId
                    ConnectionGuard                = $connectionGuard
                    PassThru                       = $PassThru
                    ReadbackGetter                 = 'Get-PurviewDeviceTenantPolicy'
                    RequireCanonicalName           = $PSCmdlet.ParameterSetName -eq 'ByName'
                    ReadbackInputName              = if ($PSCmdlet.ParameterSetName -ne 'ByIdentity') { $target.Name }
                    ReadbackIdentity               = $targetIdentity
                    ReadbackAssignedGuids          = $target.AssignedGuids
                    RequireVerifiedAcknowledgement = $true
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
