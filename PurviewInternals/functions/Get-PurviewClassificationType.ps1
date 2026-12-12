function Get-PurviewClassificationType {
    <#
    .SYNOPSIS
    Reads classification definitions from Data Governance Services GetTypesV2.
    .PARAMETER Types
    Optional classification type names, sent as the comma-separated types query parameter.
    .OUTPUTS
    An array of ordered hashtables. JSON objects, including nested TagRecords
    entries, use case-sensitive keys. JSON arrays remain arrays.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [ValidateNotNullOrEmpty()]
        [string[]]$Types,

        [string]$TenantId
    )

    $query = if ($PSBoundParameters.ContainsKey('Types')) {
        '?types=' + [uri]::EscapeDataString(($Types -join ','))
    }
    else {
        ''
    }

    $headers = Get-PurviewHomePageHeader -TenantId $TenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewClassificationType' -TenantId $TenantId -Headers $headers -PlaceholderValues @{ TypesQuery = $query }
    if ($response -isnot [array]) {
        throw 'Purview GetTypesV2 returned an unexpected response. Expected an array of classification definitions.'
    }

    foreach ($definition in $response) {
        if ($definition -isnot [System.Collections.IDictionary]) {
            throw 'Purview GetTypesV2 returned an unexpected response. Expected each classification definition to be an object.'
        }
    }

    return ,$response
}
