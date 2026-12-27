function Set-PurviewOrganizationConfig {
    <#
    .SYNOPSIS
    Update Exchange organization settings.

    .PARAMETER PassThru
    Returns the verified record after up to three reads through Get-PurviewOrganizationConfig.

    .PARAMETER AdditionalParameters
    Extra command parameters. Use the typed parameters for exposed fields.

    .PARAMETER Raw
    Returns the validated write response in its original shape.

    .EXAMPLE
    Set-PurviewOrganizationConfig -MailTipsAllTipsEnabled $true -WhatIf

    Previews the change to the organization configuration without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([object])]
    param(
        [bool]$AuditDisabled,

        [bool]$MailTipsAllTipsEnabled,

        [bool]$MailTipsExternalRecipientsTipsEnabled,

        [bool]$MailTipsGroupMetricsEnabled,

        [int]$MailTipsLargeAudienceThreshold,

        [bool]$OAuth2ClientProfileEnabled,

        [bool]$SendFromAliasEnabled,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru,

        [switch]$Raw
    )

    $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    $parameters = Get-PurviewAdminMutationParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters
    if ($PSCmdlet.ShouldProcess('Exchange organization configuration', 'Update organization settings')) {
        $change = @{
            CmdletName                     = 'Set-OrganizationConfig'
            Parameters                     = $parameters
            RefererPath                    = '/settings'
            ClientPage                     = 'Settings'
            TenantId                       = $TenantId
            ConnectionGuard                = $connectionGuard
            Raw                            = $Raw
            PassThru                       = $PassThru
            ReadbackGetter                 = 'Get-PurviewOrganizationConfig'
            RequireVerifiedAcknowledgement = $true
            RequireValueArray              = $true
            ExpectedSettings               = $parameters
        }
        Invoke-PurviewComplianceAdminChange @change -ExcludeServiceTypeHeader
    }
}
