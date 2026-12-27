function Get-PurviewAutoSensitivityLabelRule {
    <#
    .SYNOPSIS
    Lists Purview auto-sensitivity label rules.

    .DESCRIPTION
    Runs Get-AutoSensitivityLabelRule through the Purview Admin API and streams the returned records.

    .PARAMETER Identity
    Exact rule name or identifier to match.

    .PARAMETER Policy
    Exact policy name or identifier to match.

    .PARAMETER Raw
    Returns the Admin API payload with its envelope. Raw cannot be combined with Identity or Policy.

    .EXAMPLE
    Get-PurviewAutoSensitivityLabelRule -Identity 'Invoice identifiers'

    Looks up the auto-labeling rule by its identity.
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
        CmdletName        = 'Get-AutoSensitivityLabelRule'
        RefererPath       = '/informationprotection/autosensitivitylabeling'
        ClientPage        = 'autosensitivitylabeling@mip'
        TenantId          = $TenantId
        PreserveJsonArray = $true
        AdditionalHeaders = @{
            'x-clientpkgversion' = '1.1.722.14'
            'x-servicetype'      = 'Ucc'
        }
    }
    $response = Invoke-PurviewAdminApiCommand @request
    if (Test-PurviewComplianceAdminError -Response $response) {
        throw 'Purview reported that Get-AutoSensitivityLabelRule failed.'
    }
    if ($Raw) {
        if ($response -is [array]) {
            return ,$response
        }
        return $response
    }

    Select-PurviewComplianceRule -Response $response -Identity $Identity -Policy $Policy
}
