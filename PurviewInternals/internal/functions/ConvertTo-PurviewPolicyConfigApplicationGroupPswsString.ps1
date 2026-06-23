function ConvertTo-PurviewPolicyConfigApplicationGroupPswsString {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [object]$InputObject
    )

    $resolvedObject = if ($InputObject -is [string]) {
        ConvertFrom-PurviewJsonValue -Value $InputObject
    }
    else {
        $InputObject
    }

    if ($null -eq $resolvedObject) {
        throw 'An endpoint DLP application group entry cannot be null.'
    }

    $groupOutput = [ordered]@{}
    foreach ($property in @($resolvedObject.PSObject.Properties)) {
        if ($property.Name -eq 'Apps') {
            $normalizedApps = @($property.Value | ForEach-Object { ConvertTo-PurviewEndpointDlpApplicationRecord -InputObject $_ } | ForEach-Object { [pscustomobject]$_ })
            $groupOutput[$property.Name] = ($normalizedApps | ConvertTo-Json -Depth 25 -Compress)
            continue
        }

        $groupOutput[$property.Name] = $property.Value
    }

    if (-not $groupOutput.Contains('Apps')) {
        $groupOutput['Apps'] = (@() | ConvertTo-Json -Depth 25 -Compress)
    }

    return ($groupOutput | ConvertTo-Json -Depth 25 -Compress)
}
