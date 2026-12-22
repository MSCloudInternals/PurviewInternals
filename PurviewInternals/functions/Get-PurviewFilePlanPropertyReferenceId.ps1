function Get-PurviewFilePlanPropertyReferenceId {
    <#
    .SYNOPSIS
    Lists Purview file plan reference IDs.

    .DESCRIPTION
    Runs Get-FilePlanPropertyReferenceId through the Purview Admin API and streams the returned records.

    .PARAMETER Identity
    Exact file plan property name or identifier to match.

    .PARAMETER Raw
    Returns the Admin API payload with its envelope. Raw cannot be combined with Identity.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [string]$TenantId,

        [switch]$Raw
    )

    if ($Raw -and $Identity) {
        throw '-Raw cannot be combined with -Identity.'
    }

    $request = @{
        CmdletName        = 'Get-FilePlanPropertyReferenceId'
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
        throw 'Purview reported that Get-FilePlanPropertyReferenceId failed.'
    }
    if ($Raw) {
        if ($response -is [array]) {
            return ,$response
        }
        return $response
    }

    # Validate the entire response before passing any records to a downstream command.
    $records = @(Get-PurviewComplianceAdminRecord -Response $response)
    $records | Where-Object {
        -not $Identity -or (Test-PurviewComplianceIdentifierMatch -Target $Identity -Values @(
            $_.Name, $_.DisplayName, $_.UnrestrictedName, $_.Identity, $_.Guid, $_.ImmutableId
        ))
    }
}
