function Remove-PurviewDlpSensitiveInformationTypeRulePackage {
    <#
    .SYNOPSIS
    Removes a Purview DLP sensitive information type rule package.

    .DESCRIPTION
    Runs Remove-DlpSensitiveInformationTypeRulePackage through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the DLP sensitive information type rule package.

    .PARAMETER Name
    The canonical name of the resource.

    .PARAMETER InputObject
    A record, a native collection of records, or an unambiguous response envelope.
    You can also pipe individual records.

    .EXAMPLE
    Remove-PurviewDlpSensitiveInformationTypeRulePackage -Identity 'Invoice classifiers' -WhatIf

    Reads the local XML package and previews the operation without uploading it.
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
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'RulePackageId' -PreferAssignedGuid `
                -ValidateRecordIdentity -IncludeSourceField -AllowScalarResultData
        }
        else {
            $directIdentity = if ($PSCmdlet.ParameterSetName -eq 'ByName') { $Name } else { $Identity }
            Resolve-PurviewCompliancePipelineIdentity -Identity $directIdentity -IncludeSourceField
        }

        foreach ($target in $identities) {
            $parameters = @{ Identity = $target.Identity; Confirm = $false }
            if ($PSCmdlet.ShouldProcess($target.Identity, 'Remove Purview DLP sensitive information type rule package')) {
                $change = @{
                    CmdletName                     = 'Remove-DlpSensitiveInformationTypeRulePackage'
                    Parameters                     = $parameters
                    RefererPath                    = '/dataclassification/classifiers'
                    ClientPage                     = 'Classifiers'
                    TenantId                       = $TenantId
                    ConnectionGuard                = $connectionGuard
                    RequireCanonicalName           = $PSCmdlet.ParameterSetName -eq 'ByName'
                    ReadbackIdentity               = $target.Identity
                    ReadbackIdentitySource         = $target.SourceField
                    ReadbackInputName              = if ($PSCmdlet.ParameterSetName -ne 'ByIdentity') { $target.Name }
                    ReadbackAssignedGuids          = $target.AssignedGuids
                    ResourceIdProperty             = 'RulePackageId'
                    RequireVerifiedAcknowledgement = $true
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
