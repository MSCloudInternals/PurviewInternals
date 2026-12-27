function Get-PurviewDlpKeywordDictionary {
    <#
    .SYNOPSIS
    Lists DLP keyword dictionaries.

    .DESCRIPTION
    Runs Get-DlpKeywordDictionary through the Purview Admin API. Filters match exact strings without regard to case.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape. Raw cannot be combined with filters.

    .EXAMPLE
    Get-PurviewDlpKeywordDictionary -Identity 'Project codes'

    Looks up the DLP keyword dictionary by its identity.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [string]$TenantId,

        [switch]$Raw
    )

    $read = @{
        CmdletName                 = 'Get-DlpKeywordDictionary'
        RefererPath                = '/dataclassification/sensitiveinfotypes'
        ClientPage                 = 'sensitiveinfotypes@mip'
        TenantId                   = $TenantId
        Raw                        = $Raw
        BoundParameters            = $PSBoundParameters
        ResourceIdentityProperties = 'DictionaryId', 'KeywordDictionaryId'
        FilterProperties           = [ordered]@{
            Identity = 'Identity', 'Name', 'DisplayName', 'UnrestrictedName', 'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'Id', 'DictionaryId', 'KeywordDictionaryId'
        }
    }
    Invoke-PurviewComplianceAdminRead @read
}
