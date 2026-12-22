function Get-PurviewRetentionTagStorage {
    <#
    .SYNOPSIS
    Lists retention tag storage records.

    .DESCRIPTION
    Runs Get-ComplianceTagStorage through the Purview Admin API. Filters match exact strings without regard to case.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape. Raw cannot be combined with filters.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [string]$TenantId,

        [switch]$Raw
    )

    if ($Raw -and ($PSBoundParameters.ContainsKey('Identity'))) {
        throw '-Raw cannot be combined with -Identity.'
    }

    $request = @{
        CmdletName        = 'Get-ComplianceTagStorage'
        RefererPath       = '/datalifecyclemanagement/microsoft365/labels'
        ClientPage        = 'datalifecyclemanagementlabels@mip'
        TenantId          = $TenantId
        PreserveJsonArray = $true
        AdditionalHeaders = @{
            'x-clientpkgversion' = '1.1.722.14'
            'x-servicetype'      = 'Ucc'
        }
    }
    $response = Invoke-PurviewAdminApiCommand @request
    if (Test-PurviewComplianceAdminError -Response $response) {
        throw 'Purview reported that Get-ComplianceTagStorage failed.'
    }
    if ($Raw) {
        if ($response -is [array]) {
            return ,$response
        }
        return $response
    }

    $records = @(Get-PurviewComplianceAdminRecord -Response $response -ResourceIdProperty 'TagId', 'ComplianceTagId', 'LabelId')
    $records | Where-Object {
        (-not $PSBoundParameters.ContainsKey('Identity') -or (Test-PurviewComplianceIdentifierMatch -StrictString -Target $Identity -Values @(
            $_.Identity, $_.Name, $_.DisplayName, $_.UnrestrictedName, $_.Guid, $_.ImmutableId, $_.ImmutableIdentity, $_.ExchangeObjectId, $_.Id, $_.TagId, $_.ComplianceTagId, $_.LabelId
        )))
    }
}
