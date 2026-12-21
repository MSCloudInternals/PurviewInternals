function Get-PurviewRoleDefinition {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$RoleId,

        [ValidateSet('BuiltIn', 'Custom')]
        [string]$Type,

        [switch]$DisabledOnly,

        [string]$Permission,

        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'Permissions' -TenantId $TenantId
    $response = @(Invoke-PurviewRegisteredRoute -Name 'GetPurviewRoleDefinition' -Headers $headers -TenantId $TenantId)
    $output = @($response | ForEach-Object { ConvertTo-PurviewRoleRecord -RoleDefinition $_ })

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @(
            $output | Where-Object {
                $_.DisplayName -like $Name -or
                $_.Name -like $Name
            }
        )
    }

    if (-not [string]::IsNullOrWhiteSpace($RoleId)) {
        $output = @($output | Where-Object { $_.RoleId -eq $RoleId })
    }

    if ($PSBoundParameters.ContainsKey('Type')) {
        $matchBuiltIn = $Type -eq 'BuiltIn'
        $output = @($output | Where-Object { $_.IsBuiltIn -eq $matchBuiltIn })
    }

    if ($DisabledOnly) {
        $output = @($output | Where-Object { -not $_.IsEnabled })
    }

    if (-not [string]::IsNullOrWhiteSpace($Permission)) {
        $output = @(
            $output | Where-Object {
                @($_.AllowedActions | Where-Object { $_ -like $Permission }).Count -gt 0
            }
        )
    }

    return @($output)
}
