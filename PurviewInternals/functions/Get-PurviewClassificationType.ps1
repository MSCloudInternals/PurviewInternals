function Get-PurviewClassificationType {
    <#
    .SYNOPSIS
    Reads classification definitions from Data Governance Services GetTypesV2.
    .PARAMETER Types
    One classification type name per array element. Defaults to the Home page
    selection of SensitiveInformationType, Sensitivity, Retention and TrainableClassifier.
    Omitting Types uses that filter. The unfiltered service call returned HTTP 500.
    .OUTPUTS
    An array of ordered hashtables. JSON objects, including nested TagRecords
    entries, use case-sensitive keys. JSON arrays remain arrays.

    .EXAMPLE
    Get-PurviewClassificationType | Select-Object -First 5

    Shows five classification types to help choose a filter.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string[]]$Types,

        [string]$TenantId
    )

    $placeholders = @{}
    if ($PSBoundParameters.ContainsKey('Types')) {
        $encodedTypes = foreach ($type in $Types) {
            if ([string]::IsNullOrWhiteSpace($type) -or $type.Trim() -cne $type -or $type -match '[,\p{Cc}]') {
                throw 'Supply one nonblank type per element without commas, control characters or surrounding whitespace.'
            }
            [uri]::EscapeDataString($type)
        }
        $placeholders.Types = $encodedTypes -join ','
    }

    $headers = Get-PurviewPageHeader -Page 'Home' -TenantId $TenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewClassificationType' -TenantId $TenantId -Headers $headers -PlaceholderValues $placeholders `
        -PreserveJsonArray -PreserveJsonDateStrings -JsonAsHashtable
    if ($response -isnot [array]) {
        throw 'Purview GetTypesV2 returned an unexpected response. Expected an array of classification definitions.'
    }

    foreach ($definition in $response) {
        if ($definition -isnot [System.Collections.IDictionary]) {
            throw 'Purview GetTypesV2 returned an unexpected response. Expected each classification definition to be an object.'
        }
    }

    # Preserve the definition array for empty and single-item responses.
    return ,$response
}
