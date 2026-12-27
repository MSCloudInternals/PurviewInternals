function Get-PurviewAdministrativeUnit {
    <#
    .SYNOPSIS
    Gets administrative units from Purview.

    .EXAMPLE
    Get-PurviewAdministrativeUnit -Name 'Europe'

    Returns matching administrative units for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$Id,

        [switch]$RestrictedOnly,

        [string]$TenantId
    )

    function ConvertTo-PurviewAdministrativeUnitRecord {
        param(
            [Parameter(Mandatory)]
            $AdministrativeUnit
        )

        return [pscustomobject][ordered]@{
            DisplayName                 = [string]$AdministrativeUnit.displayName
            Id                          = [string]$AdministrativeUnit.id
            Description                 = [string]$AdministrativeUnit.description
            IsMemberManagementRestricted = $true -eq (ConvertFrom-PurviewBooleanValue $AdministrativeUnit.isMemberManagementRestricted)
            MembershipType              = [string]$AdministrativeUnit.membershipType
            MembershipRule              = [string]$AdministrativeUnit.membershipRule
            MembershipRuleState         = [string]$AdministrativeUnit.membershipRuleProcessingState
            Visibility                  = [string]$AdministrativeUnit.visibility
            DeletedDateTime             = ConvertFrom-PurviewDateTimeValue $AdministrativeUnit.deletedDateTime
            Raw                         = $AdministrativeUnit
        }
    }

    $seenLinks = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $headers = Get-PurviewPageHeader -Page 'AdministrativeUnit' -TenantId $TenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewAdministrativeUnit' -Headers $headers -TenantId $TenantId
    $administrativeUnits = [System.Collections.Generic.List[object]]::new()

    while ($null -ne $response) {
        if ($response.PSObject.Properties.Name -contains 'value') {
            $administrativeUnits.AddRange(@($response.value))
        }
        else {
            $administrativeUnits.AddRange(@($response))
        }

        $nextLink = $response.PSObject.Properties['@odata.nextLink'].Value
        if ($null -eq $nextLink -or ($nextLink -is [string] -and [string]::IsNullOrWhiteSpace($nextLink))) {
            break
        }

        $uri = Resolve-PurviewGraphNextLink -NextLink $nextLink -Collection 'directory/administrativeUnits' -SeenLinks $seenLinks
        $response = Invoke-PurviewProxyRequest -Uri $uri -GraphContinuation -Method Get -Headers $headers -TenantId $TenantId
    }

    $output = @($administrativeUnits | ForEach-Object { ConvertTo-PurviewAdministrativeUnitRecord -AdministrativeUnit $_ })

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.DisplayName -like $Name })
    }

    if (-not [string]::IsNullOrWhiteSpace($Id)) {
        $output = @($output | Where-Object { $_.Id -eq $Id })
    }

    if ($RestrictedOnly) {
        $output = @($output | Where-Object IsMemberManagementRestricted)
    }

    return @($output)
}
