function Get-PurviewAutoSensitivityLabelPolicy {
    <#
    .SYNOPSIS
    Gets auto-labeling policies from Purview.

    .PARAMETER Status
    Reports aggregate test counters and distribution states from inventory. Cannot be
    combined with Raw. Zero counts do not establish completion or absence of matches.

    .PARAMETER Identity
    Filters by exact policy name or identifier. Cannot be combined with Raw.

    .EXAMPLE
    Get-PurviewAutoSensitivityLabelPolicy -Status -Identity 'Pilot'

    Checks reported test and distribution status for Pilot.

    .EXAMPLE
    Get-PurviewAutoSensitivityLabelPolicy | Select-Object -First 5

    Shows up to five auto-labeling policies visible to the current account.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw,

        [switch]$Status,

        [ValidateNotNullOrEmpty()]
        [string]$Identity
    )

    if ($Raw -and ($Status -or $Identity)) {
        throw '-Raw cannot be combined with -Status or -Identity.'
    }

    $routeName = 'GetAutoSensitivityLabelPolicy'
    try {
        $response = Invoke-PurviewRegisteredRoute -Name $routeName -TenantId $TenantId -PreserveJsonArray -PreserveJsonDateStrings:$Status -RequireHttp200:$Status `
            -ValidateJsonMemberNames:$Status
    }
    catch {
        if ($Status) { throw 'Unable to retrieve auto-label policy status.' }
        throw
    }

    if ($Status) {
        Get-PurviewPolicyReport -Response $response -ResourceName $routeName -View AutoLabelStatus -Identity $Identity
        return
    }
    if ($Identity) {
        Resolve-PurviewDataInsightsResult -Response $response -ResourceName $routeName | Where-Object {
            Test-PurviewRecordIdentity -Record $_ -Identity $Identity -NormalizeGuid `
                -Fields 'Name', 'DisplayName', 'Identity', 'PolicyId', 'Guid', 'ImmutableId', 'Id', 'ExchangeObjectId'
        }
        return
    }
    Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName $routeName
}
