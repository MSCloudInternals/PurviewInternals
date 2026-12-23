function New-PurviewDlpSensitiveInformationTypeRulePackage {
    <#
    .SYNOPSIS
    Creates a DLP sensitive information type rule package.

    .DESCRIPTION
    Runs New-DlpSensitiveInformationTypeRulePackage through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER FileData
    The rule package file contents as bytes.

    .PARAMETER AdditionalParameters
    Extra parameters for New-DlpSensitiveInformationTypeRulePackage. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [AllowEmptyCollection()]
        [byte[]]$FileData,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ($FileData.Length -eq 0) {
            throw 'FileData must contain a rule package.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ParameterValue @{ FileData = [Convert]::ToBase64String($FileData) } -ReservedParameter 'Guid', 'Id', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'ExcludeServiceTypeHeader', 'RulePackageId', 'RuleCollectionName'
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant

        if ($PSCmdlet.ShouldProcess('DLP sensitive information type rule package file', 'Import rule package')) {
            $change = @{
                CmdletName                     = 'New-DlpSensitiveInformationTypeRulePackage'
                Parameters                     = $parameters
                RefererPath                    = '/dataclassification/classifiers'
                ClientPage                     = 'Classifiers'
                TenantId                       = $TenantId
                ConnectionGuard                = $connectionGuard
                PassThru                       = $PassThru
                ReadbackGetter                 = 'Get-PurviewDlpSensitiveInformationTypeRulePackage'
                ReadbackIdentityFromAcknowledgement = $true
                ResourceIdProperty             = 'RulePackageId', 'RuleCollectionName'
                RequireVerifiedAcknowledgement = $true
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
