function Get-PurviewAutoSensitivityLabelPolicy {
    <#
    .SYNOPSIS
    Gets auto-labeling policies from Purview.

    .PARAMETER Status
    Reports aggregate test counters and distribution states from inventory. Cannot be
    combined with Raw. Zero counts do not establish completion or absence of matches.

    .PARAMETER AdminDetail
    Requests test and distribution status for one policy GUID. Cannot be combined
    with Status or Raw. Returns aggregate status without individual matches.

    .PARAMETER SharePointSite
    Compares a literal HTTPS site URL locally against the policy's configured
    SharePoint scope. Requires AdminDetail. Does not check enforcement.

    .PARAMETER Identity
    Filters by exact policy name or identifier. Cannot be combined with Raw.

    .EXAMPLE
    Get-PurviewAutoSensitivityLabelPolicy -AdminDetail -Identity $policy.Guid

    Checks the test status for a policy selected from inventory.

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

        [Alias('S')]
        [switch]$Status,

        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [switch]$AdminDetail,

        [ValidateNotNullOrWhiteSpace()]
        [string]$SharePointSite
    )

    if ($SharePointSite -and (-not $AdminDetail -or
        -not (Test-PurviewRetentionLiteral -Location $SharePointSite -Workload SharePoint))) {
        throw '-SharePointSite requires -AdminDetail and a literal HTTPS site URL.'
    }

    if ($AdminDetail) {
        $policyGuid = Get-PurviewComplianceAssignedGuid -Value $Identity
        if (-not $policyGuid -or $Status -or $Raw) {
            throw 'Specify one assigned auto-label policy GUID with -Identity and omit -Status and -Raw.'
        }
        $ErrorActionPreference = 'Stop'
        $previousError = if ($global:Error.Count -gt 0) { $global:Error[0] }
        try {
            $session = $script:purviewPortalSession
            $guard = Get-PurviewComplianceConnectionGuard -TrackActiveTenant
            $tenant = Resolve-PurviewSessionTenantId -WebSession $session -TenantId $TenantId
            if (-not $session -or $tenant -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9.-]*\z') {
                throw 'Missing session or invalid tenant.'
            }
            $request = New-PurviewUccAdminRequest -TenantId $tenant `
                -RefererPath '/informationprotection/autosensitivitylabeling' -ClientPage 'autosensitivitylabeling@mip'
            Assert-PurviewConnectionNotDisconnected @guard
            $response = Invoke-PurviewAdminApiCommand @request -CmdletName 'Get-AutoSensitivityLabelPolicy' -WebSession $session `
                -Parameters @{ Identity = $policyGuid; IncludeTestModeResults = $true; DistributionDetail = $true } `
                -RequireHttp200 -PreserveJsonArray -PreserveJsonDateStrings
            Assert-PurviewConnectionNotDisconnected @guard -AfterDispatch
            $report = Get-PurviewPolicyReport -Response $response -ResourceName GetAutoSensitivityLabelPolicy `
                -View AutoLabelStatus -DetailGuid $policyGuid
            if ([string]::IsNullOrWhiteSpace($report.DistributionStatus) -or
                'TestModeStatus' -notin $report.PSObject.Properties.Name) {
                throw 'Missing policy status.'
            }
            if ($SharePointSite) {
                $scope = Resolve-PurviewPolicySharePointScope -Record $response.value[0] -Site $SharePointSite
                $report | Add-Member -NotePropertyName SharePointScope -NotePropertyValue $scope
            }
            Assert-PurviewConnectionNotDisconnected @guard -AfterDispatch
            if (-not [object]::ReferenceEquals($session, $script:purviewPortalSession)) { throw 'Session changed.' }
        }
        catch {
            Clear-PurviewAuthErrorHistory -Previous $previousError
            throw 'Unable to verify auto-label policy test status. Check the policy GUID and active Purview connection.'
        }
        $report
        return
    }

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
