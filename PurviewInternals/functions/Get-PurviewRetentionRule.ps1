function Get-PurviewRetentionRule {
    <#
    .SYNOPSIS
    Lists Purview retention rules.

    .DESCRIPTION
    Runs Get-RetentionComplianceRule through the Purview Admin API and streams the returned records.

    .PARAMETER Identity
    Exact rule name or identifier to match.

    .PARAMETER Policy
    Exact policy name or identifier to match.

    .PARAMETER Raw
    Returns the Admin API payload with its envelope. Raw cannot be combined with Identity or Policy.

    .EXAMPLE
    Get-PurviewRetentionRule -Policy 'Finance retention' | Select-Object Name, RuleId

    Shows the rules for one policy. Check the assigned ID before changing a rule.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [ValidateNotNullOrEmpty()]
        [string]$Policy,

        [string]$TenantId,

        [switch]$Raw
    )

    if ($Raw -and ($Identity -or $Policy)) {
        throw '-Raw cannot be combined with -Identity or -Policy.'
    }

    $request = @{
        CmdletName        = 'Get-RetentionComplianceRule'
        RefererPath       = '/datalifecyclemanagement/microsoft365/retentionpolicies'
        ClientPage        = 'datalifecyclemanagementretentionpolicies@mip'
        TenantId          = $TenantId
        PreserveJsonArray = $true
        AdditionalHeaders = @{
            'x-clientpkgversion' = '1.1.722.14'
            'x-servicetype'      = 'Ucc'
        }
    }
    $response = Invoke-PurviewAdminApiCommand @request
    if (Test-PurviewComplianceAdminError -Response $response) {
        throw 'Purview reported that Get-RetentionComplianceRule failed.'
    }
    if ($Raw) {
        if ($response -is [array]) {
            return ,$response
        }
        return $response
    }

    Select-PurviewComplianceRule -Response $response -Identity $Identity -Policy $Policy -RequireUniqueAssignedIds
}
