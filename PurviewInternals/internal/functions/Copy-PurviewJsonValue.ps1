function Copy-PurviewJsonValue {
    param($Value)

    # Test the base object so wrapped scalars keep their native properties.
    if ($Value.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject]) {
        $copy = $Value.PSObject.Copy()
        foreach ($property in $copy.PSObject.Properties) {
            $property.Value = Copy-PurviewJsonValue -Value $property.Value
        }
        return $copy
    }

    if ($Value -is [array]) {
        $copy = $Value.Clone()
        for ($index = 0; $index -lt $copy.Length; $index++) {
            $copy[$index] = Copy-PurviewJsonValue -Value $copy[$index]
        }
        return ,$copy
    }

    return $Value
}
