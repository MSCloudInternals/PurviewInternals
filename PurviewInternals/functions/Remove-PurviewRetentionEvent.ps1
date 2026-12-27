function Remove-PurviewRetentionEvent {
    <#
    .SYNOPSIS
    Removes a Purview retention event.

    .DESCRIPTION
    Runs Remove-ComplianceRetentionEvent through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the retention event.

    .PARAMETER Name
    The canonical name of the resource.

    .PARAMETER InputObject
    A record, a native collection of records, or an unambiguous response envelope.
    You can also pipe individual records.

    .EXAMPLE
    Remove-PurviewRetentionEvent -Identity 'Contract end' -WhatIf

    Previews removal of the retention event without writing changes.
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
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'EventId', 'RetentionEventId' -PreferAssignedGuid -ValidateRecordIdentity -IncludeSourceField
        }
        else {
            $directIdentity = if ($PSCmdlet.ParameterSetName -eq 'ByName') { $Name } else { $Identity }
            Resolve-PurviewCompliancePipelineIdentity -Identity $directIdentity -IncludeSourceField
        }

        foreach ($target in $identities) {
            $parameters = @{ Identity = $target.Identity; Confirm = $false }
            if ($PSCmdlet.ShouldProcess($target.Identity, 'Remove Purview retention event')) {
                $change = @{
                    CmdletName                     = 'Remove-ComplianceRetentionEvent'
                    Parameters                     = $parameters
                    RefererPath                    = '/recordsmanagement/events'
                    ClientPage                     = 'RecordsManagement'
                    TenantId                       = $TenantId
                    ConnectionGuard                = $connectionGuard
                    RequireCanonicalName           = $PSCmdlet.ParameterSetName -eq 'ByName'
                    ReadbackIdentity               = $target.Identity
                    ReadbackInputName              = if ($PSCmdlet.ParameterSetName -ne 'ByIdentity') { $target.Name }
                    ReadbackAssignedGuids          = $target.AssignedGuids
                    ResourceIdProperty             = 'EventId', 'RetentionEventId'
                    RequireVerifiedAcknowledgement = $true
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
