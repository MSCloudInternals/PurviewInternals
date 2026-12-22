function Get-PurviewManagementRole {
    <#
    .SYNOPSIS
    Lists management roles.

    .DESCRIPTION
    Runs Get-ManagementRole through the Purview Admin API. Filters match exact strings without regard to case.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape. Raw cannot be combined with filters.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [ValidateNotNullOrEmpty()]
        [string]$RoleType,

        [string]$TenantId,

        [switch]$Raw
    )

    if ($Raw -and ($PSBoundParameters.ContainsKey('Identity') -or $PSBoundParameters.ContainsKey('RoleType'))) {
        throw '-Raw cannot be combined with -Identity or -RoleType.'
    }

    $request = @{
        CmdletName        = 'Get-ManagementRole'
        RefererPath       = '/settings/purviewpermissions'
        ClientPage        = 'purviewpermissions@permission'
        TenantId          = $TenantId
        PreserveJsonArray = $true
        AdditionalHeaders = @{
            'x-clientpkgversion' = '1.1.722.14'
            'x-servicetype'      = 'Ucc'
        }
    }
    $response = Invoke-PurviewAdminApiCommand @request
    if (Test-PurviewComplianceAdminError -Response $response) {
        throw 'Purview reported that Get-ManagementRole failed.'
    }
    if ($Raw) {
        if ($response -is [array]) {
            return ,$response
        }
        return $response
    }

    $records = @(Get-PurviewComplianceAdminRecord -Response $response -ResourceIdProperty 'RoleId')
    $records | Where-Object {
        (-not $PSBoundParameters.ContainsKey('Identity') -or (Test-PurviewComplianceIdentifierMatch -StrictString -Target $Identity -Values @(
            $_.Identity, $_.Name, $_.DisplayName, $_.UnrestrictedName, $_.Guid, $_.ImmutableId, $_.ImmutableIdentity, $_.ExchangeObjectId, $_.Id, $_.RoleId
        ))) -and
        (-not $PSBoundParameters.ContainsKey('RoleType') -or (Test-PurviewComplianceIdentifierMatch -StrictString -Target $RoleType -Values @(
            $_.RoleType
        )))
    }
}
