function ConvertTo-PurviewFileExtensionValue {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [object]$InputObject
    )

    process {
        $resolvedValue = $null
        if ($InputObject -is [string]) {
            $resolvedValue = $InputObject
        }
        else {
            foreach ($candidateName in @('Extension', 'FileExtension', 'extension', 'fileExtension', 'Value', 'value')) {
                if ($InputObject.PSObject.Properties.Name -contains $candidateName -and -not [string]::IsNullOrWhiteSpace([string]$InputObject.$candidateName)) {
                    $resolvedValue = [string]$InputObject.$candidateName
                    break
                }
            }
        }

        if ([string]::IsNullOrWhiteSpace([string]$resolvedValue)) {
            throw 'A file extension value cannot be null or empty.'
        }

        $normalizedValue = [string]$resolvedValue
        while ($normalizedValue.StartsWith('.')) {
            $normalizedValue = $normalizedValue.Substring(1)
        }

        if ([string]::IsNullOrWhiteSpace($normalizedValue)) {
            throw 'A file extension value must contain at least one non-period character.'
        }

        return $normalizedValue
    }
}
