function ConvertTo-PurviewRoleRecord {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        $RoleDefinition,

        $RoleIdentifier = $RoleDefinition.RoleIdentifier
    )

    $allowedActions = @(
        $RoleDefinition.RolePermissions.AllowedResourceActions |
            ForEach-Object { [string]$_ } |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
            Sort-Object -Unique
    )

    return [pscustomobject][ordered]@{
        DisplayName        = [string]$RoleDefinition.DisplayName
        Name               = [string]$RoleIdentifier.Name
        RoleId             = [string]$RoleIdentifier.RoleId
        RoleType           = [string]$RoleIdentifier.RoleType
        Description        = [string]$RoleDefinition.Description
        IsEnabled          = [bool]$RoleDefinition.IsEnabled
        IsBuiltIn          = [bool]$RoleDefinition.IsBuiltIn
        IsCustom           = -not [bool]$RoleDefinition.IsBuiltIn
        AllowedActionCount = $allowedActions.Count
        AllowedActions     = $allowedActions
        Raw                = $RoleDefinition
    }
}
