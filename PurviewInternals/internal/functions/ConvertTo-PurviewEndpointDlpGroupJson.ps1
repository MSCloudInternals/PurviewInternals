function ConvertTo-PurviewEndpointDlpGroupJson {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [object[]]$Groups
    )

    $sanitizedGroups = @(
        foreach ($group in @($Groups)) {
            if ($null -eq $group) {
                continue
            }

            $sanitizedGroup = [ordered]@{}
            foreach ($property in @($group.PSObject.Properties)) {
                if ($property.Name -ceq 'groupId') {
                    continue
                }

                $sanitizedGroup[$property.Name] = $property.Value
            }

            [pscustomobject]$sanitizedGroup
        }
    )

    return (@{
        groups = $sanitizedGroups
    } | ConvertTo-Json -Depth 25 -Compress)
}
