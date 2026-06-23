function Find-PurviewInformationBarrierRecord {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [object[]]$Records,

        [Parameter(Mandatory)]
        [string]$Identity,

        [Parameter(Mandatory)]
        [string[]]$IdentityProperties,

        [Parameter(Mandatory)]
        [string]$RecordType
    )

    $matchedRecords = @(
        $Records | Where-Object {
            $record = $_
            foreach ($propertyName in $IdentityProperties) {
                if ($record.PSObject.Properties.Name -notcontains $propertyName) {
                    continue
                }

                if ([string]::IsNullOrWhiteSpace([string]$record.$propertyName)) {
                    continue
                }

                if ([string]$record.$propertyName -eq $Identity) {
                    return $true
                }
            }

            return $false
        }
    )

    if ($matchedRecords.Count -eq 0) {
        throw "No Information Barriers $RecordType matched identity '$Identity'."
    }

    if ($matchedRecords.Count -gt 1) {
        throw "Multiple Information Barriers $RecordType records matched identity '$Identity'. Use a more specific identity."
    }

    return $matchedRecords[0]
}
