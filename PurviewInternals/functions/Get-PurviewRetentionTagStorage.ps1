function Get-PurviewRetentionTagStorage {
    <#
    .SYNOPSIS
    Lists retention tag storage records.

    .DESCRIPTION
    Runs Get-ComplianceTagStorage through the Purview Admin API. Filters match exact strings without regard to case.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape. Raw cannot be combined with filters.

    .EXAMPLE
    Get-PurviewRetentionTagStorage -Identity 'Invoices'

    Looks up the retention tag storage by its identity.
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
        CmdletName                 = 'Get-ComplianceTagStorage'
        RefererPath                = '/datalifecyclemanagement/microsoft365/labels'
        ClientPage                 = 'datalifecyclemanagementlabels@mip'
        TenantId                   = $TenantId
        Raw                        = $Raw
        BoundParameters            = $PSBoundParameters
        ResourceIdentityProperties = 'TagId', 'ComplianceTagId', 'LabelId'
        FilterProperties           = [ordered]@{
            Identity = 'Identity', 'Name', 'DisplayName', 'UnrestrictedName', 'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'Id', 'TagId', 'ComplianceTagId', 'LabelId'
        }
    }
    Invoke-PurviewComplianceAdminRead @read
}
