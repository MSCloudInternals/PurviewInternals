function Get-PurviewEntraRole {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$TemplateId,

        [switch]$AssignedOnly,

        [string]$TenantId
    )

    function ConvertTo-PurviewEntraRoleMemberRecord {
        param(
            [Parameter(Mandatory)]
            $Member
        )

        return [pscustomobject][ordered]@{
            UserId   = [string]$Member.Id
            UserName = [string]$Member.UserName
        }
    }

    function ConvertTo-PurviewEntraRoleRecord {
        param(
            [Parameter(Mandatory)]
            $Role
        )

        $members = @($Role.Users |
            Where-Object { $null -ne $_ } |
            ForEach-Object { ConvertTo-PurviewEntraRoleMemberRecord -Member $_ })
        $resolvedTemplateId = [string]$Role.TemplateId
        if (-not [string]::IsNullOrWhiteSpace($resolvedTemplateId)) {
            $resolvedTemplateId = $resolvedTemplateId.Trim()
        }

        return [pscustomobject][ordered]@{
            DisplayName = [string]$Role.Name
            Id          = if ($null -eq $Role.Id) { $null } else { [string]$Role.Id }
            TemplateId  = $resolvedTemplateId
            Description = [string]$Role.Description
            IsAssigned  = $members.Count -gt 0
            MemberCount = $members.Count
            MemberNames = @($members | ForEach-Object { $_.UserName } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            Members     = $members
            Raw         = $Role
        }
    }

    $headers = Get-PurviewPageHeader -Page 'EntraRole' -TenantId $TenantId
    $requestBody = @{
        filter = @{}
    }

    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewEntraRole' -Headers $headers -TenantId $TenantId -Body $requestBody
    $responseData = $response.data
    if ($responseData.MorePagesAvailable) {
        $pagingContext = $responseData.PagingContext | ConvertTo-Json -Depth 20 -Compress
        throw "Purview Entra role paging is not yet implemented for this tenant. PagingContext: $pagingContext"
    }

    $output = @($responseData.CurrentPage |
        Where-Object { $null -ne $_ } |
        ForEach-Object { ConvertTo-PurviewEntraRoleRecord -Role $_ })

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.DisplayName -like $Name })
    }

    if (-not [string]::IsNullOrWhiteSpace($TemplateId)) {
        $output = @($output | Where-Object { $_.TemplateId -eq $TemplateId })
    }

    if ($AssignedOnly) {
        $output = @($output | Where-Object IsAssigned)
    }

    return @($output)
}
