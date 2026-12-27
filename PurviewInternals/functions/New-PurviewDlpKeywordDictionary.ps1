function New-PurviewDlpKeywordDictionary {
    <#
    .SYNOPSIS
    Creates a Purview DLP keyword dictionary.

    .DESCRIPTION
    Runs New-DlpKeywordDictionary through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER FileData
    Raw keyword dictionary bytes. Supply FileData or Terms.

    .PARAMETER Terms
    Keywords to trim and encode as UTF-8 bytes separated by line feeds. Blank entries are ignored.

    .PARAMETER AdditionalParameters
    Extra parameters for New-DlpKeywordDictionary. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    New-PurviewDlpKeywordDictionary -Name 'Project codes' -Terms 'Northwind', 'Contoso' -WhatIf

    Previews creation of a dictionary with two terms.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [string]$Description,

        [byte[]]$FileData,

        [string[]]$Terms,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank DLP keyword dictionary name.'
        }

        $parameters = Get-PurviewDlpKeywordDictionaryParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant

        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview DLP keyword dictionary')) {
            $change = @{
                CmdletName           = 'New-DlpKeywordDictionary'
                Parameters           = $parameters
                RefererPath          = '/dataclassification/sensitiveinfotypes'
                ClientPage           = 'sensitiveinfotypes@mip'
                TenantId             = $TenantId
                ConnectionGuard      = $connectionGuard
                PassThru             = $PassThru
                ReadbackGetter       = 'Get-PurviewDlpKeywordDictionary'
                VerifyReadbackName   = $true
                ReadbackIdentity     = $Name
                ResourceIdProperty   = 'DictionaryId', 'KeywordDictionaryId'
                RequireCanonicalName = $true
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
