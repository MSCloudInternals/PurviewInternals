function Get-PurviewFilePlanPropertyCitation {
    <#
    .SYNOPSIS
    Lists Purview file plan citations.

    .DESCRIPTION
    Runs Get-FilePlanPropertyCitation through the Purview Admin API and streams the returned records.

    .PARAMETER Identity
    Exact file plan property name or identifier to match.

    .PARAMETER Raw
    Returns the Admin API payload with its envelope. Raw cannot be combined with Identity.

    .EXAMPLE
    Get-PurviewFilePlanPropertyCitation -Identity 'Records schedule section 4'

    Looks up the file plan property citation by its identity.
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
        CmdletName             = 'Get-FilePlanPropertyCitation'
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
