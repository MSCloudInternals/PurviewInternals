function Get-PurviewEntraRole {
    <#
    .SYNOPSIS
    Gets Entra roles from Purview.

    .EXAMPLE
    Get-PurviewEntraRole -Name 'Compliance Administrator'

    Returns matching Entra roles for the supplied name.
    #>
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

    function ConvertTo-OrderedPagingValue ($Value) {
        if ($Value -is [System.Collections.IList]) {
            return ,@(foreach ($item in $Value) {
                ,(ConvertTo-OrderedPagingValue $item)
            })
        }

        $dictionary = $Value -is [System.Collections.IDictionary]
        if ($dictionary -or $Value.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject]) {
            [string[]]$names = @(if ($dictionary) { $Value.psbase.Keys } else { $Value.PSObject.Properties.Name })
            [array]::Sort($names, [StringComparer]::Ordinal)
            $ordered = [System.Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
            foreach ($key in $names) {
                $ordered[$key] = ConvertTo-OrderedPagingValue $Value.$key
            }
            return $ordered
        }
        return $Value
    }

    $headers = Get-PurviewPageHeader -Page 'EntraRole' -TenantId $TenantId
    $requestBody = @{
        filter = @{}
    }

    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $maxPages = 50
    $roles = for ($page = 1; $page -le $maxPages; $page++) {
        try {
            $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewEntraRole' -Headers $headers -TenantId $TenantId -Body $requestBody -ErrorAction Stop
            $data = $response.data
            if ($data.MorePagesAvailable -isnot [bool]) {
                throw 'Invalid paging flag.'
            }
            if ($data.CurrentPage -isnot [System.Collections.IList]) {
                throw 'Invalid role collection.'
            }
            foreach ($role in $data.CurrentPage) {
                if ($role -isnot [System.Collections.IDictionary] -and
                    $role.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject]) {
                    throw 'Invalid role record.'
                }
                $role
            }
            if (-not $data.MorePagesAvailable) {
                break
            }
            $context = $data.PagingContext
            if ($page -eq $maxPages -or $null -eq $context -or ($context -is [string] -and [string]::IsNullOrWhiteSpace($context))) {
                throw 'Invalid continuation or page limit exceeded.'
            }
            $key = ConvertTo-Json -InputObject (ConvertTo-OrderedPagingValue $context) -Depth 100 -Compress -WarningAction Stop
            if ($key -in '{}', '[]' -or -not $seen.Add($key)) {
                throw 'Empty or repeated paging context.'
            }
            $requestBody = @{ filter = @{}; pagingContext = $context }
        }
        catch {
            Remove-PurviewRequestErrorRecord -Record $_
            throw "Purview Entra role paging failed on page $page."
        }
    }

    $output = @($roles |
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
