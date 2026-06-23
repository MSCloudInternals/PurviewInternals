function Get-PurviewEndpointDlpFileExtensionGroup {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [string]$Name,

        [string]$Id,

        [string]$TenantId
    )

    $headers = Get-PurviewEndpointDlpPageHeader -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers

    $output = foreach ($group in @($state.FileExtensionGroups)) {
        $extensions = @($group.extensions | ForEach-Object { ConvertTo-PurviewFileExtensionValue -InputObject $_ })

        [pscustomobject][ordered]@{
            Name           = [string]$group.groupName
            Id             = if ($group.PSObject.Properties.Name -contains 'groupId') { [string]$group.groupId } else { $null }
            ExtensionCount = $extensions.Count
            Extensions     = $extensions
            Raw            = $group
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.Name -like $Name })
    }

    if (-not [string]::IsNullOrWhiteSpace($Id)) {
        $output = @($output | Where-Object { $_.Id -eq $Id })
    }

    return @($output)
}
