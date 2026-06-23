function ConvertTo-PurviewEndpointDlpApplicationRecord {
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [object]$InputObject
    )

    process {
        $resolvedObject = if ($InputObject -is [string]) {
            ConvertFrom-PurviewJsonValue -Value $InputObject
        }
        else {
            $InputObject
        }

        if ($null -eq $resolvedObject) {
            throw 'An endpoint DLP application entry cannot be null.'
        }

        $propertyBag = @{}
        if ($resolvedObject -is [System.Collections.IDictionary]) {
            foreach ($key in @($resolvedObject.Keys)) {
                $propertyBag[[string]$key] = $resolvedObject[$key]
            }
        }
        else {
            foreach ($property in @($resolvedObject.PSObject.Properties)) {
                $propertyBag[$property.Name] = $property.Value
            }
        }

        $getPropertyValue = {
            param(
                [string[]]$Candidates
            )

            foreach ($candidateName in $Candidates) {
                if ($propertyBag.ContainsKey($candidateName) -and -not [string]::IsNullOrWhiteSpace([string]$propertyBag[$candidateName])) {
                    return $propertyBag[$candidateName]
                }
            }

            return $null
        }

        $name = & $getPropertyValue @('Name', 'name')
        if ([string]::IsNullOrWhiteSpace([string]$name)) {
            throw 'Each endpoint DLP application entry must include Name.'
        }

        $executableName = & $getPropertyValue @('ExecutableName', 'Executable', 'executableName', 'executable')
        if ([string]::IsNullOrWhiteSpace([string]$executableName)) {
            throw 'Each endpoint DLP application entry must include ExecutableName.'
        }

        $toBoolean = {
            param(
                [object]$Value,
                [bool]$DefaultValue
            )

            if ($null -eq $Value -or [string]::IsNullOrWhiteSpace([string]$Value)) {
                return $DefaultValue
            }

            if ($Value -is [bool]) {
                return $Value
            }

            if ([string]$Value -match '^(true|false)$') {
                return [bool]::Parse([string]$Value)
            }

            return $DefaultValue
        }

        $output = [ordered]@{
            ExecutableName = [string]$executableName
            Name           = [string]$name
            Quarantine     = & $toBoolean (& $getPropertyValue @('Quarantine', 'quarantine', 'AutoQuarantineEnabled', 'AutoQuarantine')) $false
            FfeEnabled     = & $toBoolean (& $getPropertyValue @('FfeEnabled', 'ffeEnabled', 'FastFileEnumerationEnabled', 'FileEvidenceEnabled', 'CollectAsEvidence')) $false
        }

        foreach ($propertyName in @($propertyBag.Keys)) {
            if ($output.Contains($propertyName)) {
                continue
            }

            if ($propertyName -cmatch '^(ExecutableName|Name|Quarantine|FfeEnabled)$') {
                $output[$propertyName] = $propertyBag[$propertyName]
            }
        }

        return $output
    }
}
