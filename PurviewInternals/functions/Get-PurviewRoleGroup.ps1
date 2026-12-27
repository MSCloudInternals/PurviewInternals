function Get-PurviewRoleGroup {
    <#
    .SYNOPSIS
    Gets role groups from Purview.

    .EXAMPLE
    Get-PurviewRoleGroup -Name 'Finance reviewers'

    Returns matching role groups for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [ValidateSet('BuiltIn', 'Custom')]
        [string]$Type,

        [switch]$DisabledOnly,

        [switch]$Detailed,

        [string]$TenantId
    )

    function ConvertTo-PurviewRoleGroupRecord {
        param(
            [Parameter(Mandatory)]
            $RoleGroup,

            $Raw = $RoleGroup
        )

        $builtIn = ConvertFrom-PurviewBooleanValue $RoleGroup.IsBuiltIn
        $roleIdentifier = $RoleGroup.RoleIdentifier
        $roleIdentifiers = @($RoleGroup.RBACRoleIdentifiers | Where-Object { $null -ne $_ })
        return [pscustomobject][ordered]@{
            DisplayName          = [string]$RoleGroup.DisplayName
            Name                 = [string]$roleIdentifier.Name
            RoleId               = [string]$roleIdentifier.RoleId
            RoleType             = [string]$roleIdentifier.RoleType
            IsEnabled            = ConvertFrom-PurviewBooleanValue $RoleGroup.IsEnabled
            IsBuiltIn            = $true -eq $builtIn
            IsCustom             = $false -eq $builtIn
            IsUserRole           = $true -eq (ConvertFrom-PurviewBooleanValue $RoleGroup.IsUserRole)
            Description          = [string]$RoleGroup.Description
            RoleSet              = [string]$RoleGroup.RoleSet
            RoleAudience         = [string]$RoleGroup.RoleAudience
            RoleCount            = $roleIdentifiers.Count
            RoleNames            = @($roleIdentifiers | ForEach-Object { [string]$_.Name } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            RoleIds              = @($roleIdentifiers | ForEach-Object { [string]$_.RoleId } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            CreatedDateTime      = ConvertFrom-PurviewDateTimeValue $RoleGroup.CreationDateTime
            LastModifiedDateTime = ConvertFrom-PurviewDateTimeValue $RoleGroup.LastModifiedDateTime
            Raw                  = $Raw
        }
    }

    function ConvertTo-PurviewRoleAssignmentRecord {
        param(
            [Parameter(Mandatory)]
            $Assignment
        )

        $credIdentifier = $Assignment.CredIdentifier
        return [pscustomobject][ordered]@{
            GrantType          = [string]$Assignment.GrantType
            AudienceType       = [string]$credIdentifier.AudienceType
            AudienceId         = [string]$credIdentifier.AudienceId
            AudienceName       = [string]$credIdentifier.Name
            AudienceDisplayName = [string]$credIdentifier.DisplayName
            ScopeId            = [string]$Assignment.ScopeId
            ScopeFeature       = [string]$Assignment.ScopeFeature
            ScopeResourceType  = [string]$Assignment.ScopeResourceType
            RoleSet            = [string]$Assignment.RoleSet
            RoleAudience       = [string]$Assignment.RoleAudience
            ValidTillDateTime  = ConvertFrom-PurviewDateTimeValue $Assignment.ValidTillDatetime
            Raw                = $Assignment
        }
    }

    $headers = Get-PurviewPageHeader -Page 'Permissions' -TenantId $TenantId
    $response = @(Invoke-PurviewRegisteredRoute -Name 'GetPurviewRoleGroupDefinition' -Headers $headers -TenantId $TenantId)
    $output = foreach ($roleGroup in $response) {
        ConvertTo-PurviewRoleGroupRecord -RoleGroup $roleGroup
    }

    $filtered = @($output)
    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $filtered = @(
            $filtered | Where-Object {
                $_.DisplayName -like $Name -or
                $_.Name -like $Name -or
                @($_.RoleNames | Where-Object { $_ -like $Name }).Count -gt 0
            }
        )
    }

    if ($PSBoundParameters.ContainsKey('Type')) {
        $filtered = @($filtered | Where-Object -Property "Is$Type")
    }

    if ($DisabledOnly) {
        $filtered = @($filtered | Where-Object { $false -eq $_.IsEnabled })
    }

    if (-not $Detailed) {
        return $filtered
    }

    $roleDefinitions = @(Invoke-PurviewRegisteredRoute -Name 'GetPurviewRoleDefinition' -Headers $headers -TenantId $TenantId)
    $roleDefinitionById = @{}
    foreach ($roleDefinition in $roleDefinitions) {
        $roleDefinitionId = [string]$roleDefinition.RoleIdentifier.RoleId
        if (-not [string]::IsNullOrWhiteSpace($roleDefinitionId)) {
            $roleDefinitionById[$roleDefinitionId] = $roleDefinition
        }
    }

    $detailedOutput = foreach ($roleGroup in $filtered) {
        $roleIdentifier = [ordered]@{
            RoleType = [string]$roleGroup.RoleType
            Name     = [string]$roleGroup.Name
            RoleId   = [string]$roleGroup.RoleId
        }

        $detailBody = [ordered]@{
            Version        = '1'
            RoleIdentifier = $roleIdentifier
        }
        $detail = Invoke-PurviewRegisteredRoute -Name 'GetPurviewRoleGroupDetail' -Headers $headers -TenantId $TenantId -Body $detailBody
        $detailRecord = ConvertTo-PurviewRoleGroupRecord -RoleGroup $detail -Raw $roleGroup.Raw
        if (($DisabledOnly -and $false -ne $detailRecord.IsEnabled) -or
            ($Type -and -not $detailRecord."Is$Type")) {
            continue
        }

        $assignmentBody = [ordered]@{
            Version           = '1'
            RoleIdentifier    = $roleIdentifier
            ScopeResourceType = 'Geo'
        }
        $assignmentRaw = @(Invoke-PurviewRegisteredRoute -Name 'GetPurviewRoleGroupAssignment' -Headers $headers -TenantId $TenantId -Body $assignmentBody)
        $assignments = @($assignmentRaw | ForEach-Object { ConvertTo-PurviewRoleAssignmentRecord -Assignment $_ })
        $roles = foreach ($roleEntry in @($detail.RBACRoleIdentifiers | Where-Object { $null -ne $_ })) {
            $resolvedRoleDefinition = $roleDefinitionById[[string]$roleEntry.RoleId]
            if ($null -eq $resolvedRoleDefinition) {
                continue
            }

            ConvertTo-PurviewRoleRecord -RoleDefinition $resolvedRoleDefinition -RoleIdentifier $roleEntry
        }

        [pscustomobject][ordered]@{
            DisplayName          = $detailRecord.DisplayName
            Name                 = $detailRecord.Name
            RoleId               = $detailRecord.RoleId
            RoleType             = $detailRecord.RoleType
            IsEnabled            = $detailRecord.IsEnabled
            IsBuiltIn            = $detailRecord.IsBuiltIn
            IsCustom             = $detailRecord.IsCustom
            IsUserRole           = $detailRecord.IsUserRole
            Description          = $detailRecord.Description
            RoleSet              = $detailRecord.RoleSet
            RoleAudience         = $detailRecord.RoleAudience
            RoleCount            = $detailRecord.RoleCount
            RoleNames            = $detailRecord.RoleNames
            RoleIds              = $detailRecord.RoleIds
            AllowedActions       = @($roles | ForEach-Object { @($_.AllowedActions) } | Sort-Object -Unique)
            Roles                = @($roles)
            AssignmentCount      = $assignments.Count
            Assignments          = $assignments
            CreatedDateTime      = $detailRecord.CreatedDateTime
            LastModifiedDateTime = $detailRecord.LastModifiedDateTime
            Raw                  = $detailRecord.Raw
            DetailRaw            = $detail
            AssignmentRaw        = $assignmentRaw
        }
    }

    return @($detailedOutput)
}
