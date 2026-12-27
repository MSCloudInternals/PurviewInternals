function New-PurviewRetentionEvent {
    <#
    .SYNOPSIS
    Creates a Purview retention event.

    .DESCRIPTION
    Runs New-ComplianceRetentionEvent through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER AdditionalParameters
    Extra parameters for New-ComplianceRetentionEvent. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    New-PurviewRetentionEvent -Name 'Contract end' -EventType 'Contract expiry' -WhatIf

    Previews creation of the retention event without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$EventType,

        [datetime]$EventDateTime,

        [string]$AssetIdQuery,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name) -or [string]::IsNullOrWhiteSpace($EventType)) {
            throw 'Specify a nonblank retention event name and event type.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ReservedParameter 'Guid', 'Id', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'ExcludeServiceTypeHeader', 'EventId', 'RetentionEventId'
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant

        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview retention event')) {
            $change = @{
                CmdletName                     = 'New-ComplianceRetentionEvent'
                Parameters                     = $parameters
                RefererPath                    = '/recordsmanagement/events'
                ClientPage                     = 'RecordsManagement'
                TenantId                       = $TenantId
                ConnectionGuard                = $connectionGuard
                PassThru                       = $PassThru
                ReadbackGetter                 = 'Get-PurviewRetentionEvent'
                ReadbackIdentity               = $Name
                RequireCanonicalName           = $true
                ResourceIdProperty             = 'EventId', 'RetentionEventId'
                RequireVerifiedAcknowledgement = $true
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
