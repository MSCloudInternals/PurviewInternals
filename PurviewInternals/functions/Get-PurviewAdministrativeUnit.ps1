function Get-PurviewAdministrativeUnit {
    [CmdletBinding()]
    [OutputType([object[]])]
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
            IsMemberManagementRestricted = [bool]$AdministrativeUnit.isMemberManagementRestricted
            MembershipType              = [string]$AdministrativeUnit.membershipType
            MembershipRule              = [string]$AdministrativeUnit.membershipRule
            MembershipRuleState         = [string]$AdministrativeUnit.membershipRuleProcessingState
            Visibility                  = [string]$AdministrativeUnit.visibility
            DeletedDateTime             = if ($AdministrativeUnit.deletedDateTime) { [datetime]$AdministrativeUnit.deletedDateTime } else { $null }
            Raw                         = $AdministrativeUnit
        }
    }

    function Resolve-PurviewAdministrativeUnitNextLink {
        param(
            [Parameter(Mandatory)]
            [string]$NextLink
        )

        if ($NextLink -match '^https://graph\.microsoft\.com/') {
            return $NextLink -replace '^https://graph\.microsoft\.com', 'https://purview.microsoft.com/apiproxy/msgraph'
        }

        return $NextLink
    }

    $headers = Get-PurviewAdministrativeUnitPageHeader -TenantId $TenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewAdministrativeUnit' -Headers $headers -TenantId $TenantId
    $administrativeUnits = @()

    while ($null -ne $response) {
        if ($response.PSObject.Properties.Name -contains 'value') {
            $administrativeUnits += @($response.value)
        }
        else {
            $administrativeUnits += @($response)
        }

        $nextLink = if ($response.PSObject.Properties.Name -contains '@odata.nextLink') {
            [string]$response.'@odata.nextLink'
        }
        else {
            $null
        }

        if ([string]::IsNullOrWhiteSpace($nextLink)) {
            break
        }

        $response = Invoke-PurviewProxyRequest -Uri (Resolve-PurviewAdministrativeUnitNextLink -NextLink $nextLink) -Method Get -Headers $headers -TenantId $TenantId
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
