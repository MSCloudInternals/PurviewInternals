function Set-PurviewDlpKeywordDictionary {
    <#
    .SYNOPSIS
    Updates a Purview DLP keyword dictionary.

    .DESCRIPTION
    Runs Set-DlpKeywordDictionary through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the DLP keyword dictionary.

    .PARAMETER InputObject
    A record or an unambiguous response envelope. Pipe individual records to process a collection.

    .PARAMETER FileData
    Raw keyword dictionary bytes. Supply FileData or Terms.

    .PARAMETER Terms
    Keywords to trim and encode as UTF-8 bytes separated by line feeds. Blank entries are ignored.

    .PARAMETER AdditionalParameters
    Extra parameters for Set-DlpKeywordDictionary. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    Set-PurviewDlpKeywordDictionary -Identity 'Project codes' -Terms 'Northwind', 'Contoso' -WhatIf

    Previews the change to the DLP keyword dictionary without writing changes.
    #>
    [CmdletBinding(DefaultParameterSetName = 'ByIdentity', SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ParameterSetName = 'ByIdentity')]
        [Alias('Name', 'Guid', 'ImmutableId', 'Id')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'ByInputObject')]
        [object]$InputObject,

        [string]$Description,

        [byte[]]$FileData,

        [string[]]$Terms,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    begin {
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    }

    process {
        $identities = if ($PSCmdlet.ParameterSetName -eq 'ByInputObject') {
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'DictionaryId', 'KeywordDictionaryId' -PreferAssignedGuid -IncludeSourceField
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity -IncludeSourceField
        }

        $updates = Get-PurviewDlpKeywordDictionaryParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters
        $updates.Remove('Identity')
        if ($updates.psbase.Count -eq 0) {
            throw 'Specify at least one update parameter.'
        }

        foreach ($target in $identities) {
            $targetIdentity = $target.Identity
            $parameters = $updates.Clone()
            $parameters.Identity = $targetIdentity
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Update Purview DLP keyword dictionary')) {
                $change = @{
                    CmdletName             = 'Set-DlpKeywordDictionary'
                    Parameters             = $parameters
                    RefererPath            = '/dataclassification/sensitiveinfotypes'
                    ClientPage             = 'sensitiveinfotypes@mip'
                    TenantId               = $TenantId
                    ConnectionGuard        = $connectionGuard
                    PassThru               = $PassThru
                    ReadbackGetter         = 'Get-PurviewDlpKeywordDictionary'
                    VerifyReadbackName     = $true
                    ReadbackInputName      = $target.Name
                    ReadbackIdentity       = $targetIdentity
                    ResourceIdProperty     = 'DictionaryId', 'KeywordDictionaryId'
                    ReadbackIdentitySource = $target.SourceField
                    ReadbackAssignedGuids  = $target.AssignedGuids
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
