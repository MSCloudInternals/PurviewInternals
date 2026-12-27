function Set-PurviewDlpSensitiveInformationTypeRulePackage {
    <#
    .SYNOPSIS
    Updates a DLP sensitive information type rule package.

    .DESCRIPTION
    Runs Set-DlpSensitiveInformationTypeRulePackage through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER FileData
    The rule package file contents as bytes.

    .PARAMETER AdditionalParameters
    Extra parameters for Set-DlpSensitiveInformationTypeRulePackage. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    Set-PurviewDlpSensitiveInformationTypeRulePackage -FileData ([IO.File]::ReadAllBytes('./Rules.xml')) -WhatIf

    Reads the local XML package and previews the operation without uploading it.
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

        if ($PSCmdlet.ShouldProcess('DLP sensitive information type rule package file', 'Update rule package')) {
            $change = @{
                CmdletName                     = 'Set-DlpSensitiveInformationTypeRulePackage'
                Parameters                     = $parameters
                RefererPath                    = '/dataclassification/classifiers'
                ClientPage                     = 'Classifiers'
                TenantId                       = $TenantId
                ConnectionGuard                = $connectionGuard
                PassThru                       = $PassThru
                ReadbackGetter                 = 'Get-PurviewDlpSensitiveInformationTypeRulePackage'
                ReadbackIdentityFromAcknowledgement = $true
                ResourceIdProperty             = 'RulePackageId'
                RequireVerifiedAcknowledgement = $true
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
