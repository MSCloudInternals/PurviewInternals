function ConvertTo-PurviewInsiderRiskCustomIndicatorRecord {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        $Indicator
    )

    $name = foreach ($propertyName in 'displayName', 'DisplayName', 'name', 'Name', 'title', 'Title') {
        if ($Indicator.PSObject.Properties[$propertyName] -and -not [string]::IsNullOrWhiteSpace([string]$Indicator.$propertyName)) {
            [string]$Indicator.$propertyName
            break
        }
    }

    $id = foreach ($propertyName in 'id', 'Id', 'indicatorId', 'IndicatorId') {
        if ($Indicator.PSObject.Properties[$propertyName] -and -not [string]::IsNullOrWhiteSpace([string]$Indicator.$propertyName)) {
            [string]$Indicator.$propertyName
            break
        }
    }

    $type = $null
    if ($Indicator.PSObject.Properties['inputConfig'] -and $null -ne $Indicator.inputConfig -and $Indicator.inputConfig.PSObject.Properties['Type']) {
        $type = [string]$Indicator.inputConfig.Type
    } elseif ($Indicator.PSObject.Properties['type']) {
        $type = [string]$Indicator.type
    } elseif ($Indicator.PSObject.Properties['Type']) {
        $type = [string]$Indicator.Type
    }

    $isDeleted = $null
    foreach ($propertyName in 'isDeleted', 'IsDeleted', 'deleted', 'Deleted') {
        if ($Indicator.PSObject.Properties[$propertyName]) {
            $isDeleted = [bool]$Indicator.$propertyName
            break
        }
    }

    return [pscustomobject][ordered]@{
        Name      = $name
        Id        = $id
        Type      = $type
        IsDeleted = $isDeleted
        Raw       = $Indicator
    }
}
