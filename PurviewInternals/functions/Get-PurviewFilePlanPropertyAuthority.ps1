function Get-PurviewFilePlanPropertyAuthority {
    <#
    .SYNOPSIS
    Lists Purview file plan authorities.

    .DESCRIPTION
    Runs Get-FilePlanPropertyAuthority through the Purview Admin API and streams the returned records.

    .PARAMETER Identity
    Exact file plan property name or identifier to match.

    .PARAMETER Raw
    Returns the Admin API payload with its envelope. Raw cannot be combined with Identity.

    .EXAMPLE
    Get-PurviewFilePlanPropertyAuthority -Identity 'Records office'

    Looks up the file plan property authority by its identity.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [string]$TenantId,

        [switch]$Raw
    )

    $read = @{
        CmdletName             = 'Get-FilePlanPropertyAuthority'
        RefererPath            = '/datalifecyclemanagement/microsoft365/labels'
        ClientPage             = 'datalifecyclemanagementlabels@mip'
        TenantId               = $TenantId
        Raw                    = $Raw
        BoundParameters        = $PSBoundParameters
        AllowValueTypeIdentity = $true
        FilterProperties       = [ordered]@{
            Identity = 'Name', 'DisplayName', 'UnrestrictedName', 'Identity', 'Guid', 'ImmutableId'
        }
    }
    Invoke-PurviewComplianceAdminRead @read
}
