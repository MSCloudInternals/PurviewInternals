function Test-PurviewRetentionLiteral {
    param([string]$Location, [string]$Workload)

    if ($Location -match '[\s\p{Cc}*?]') { return $false }
    if ($Workload -eq 'Exchange') {
        if ($Location.Length -gt 254 -or $Location -notmatch "^([^@]{1,64})@([^@]+)$") { return $false }
        $local = $Matches[1]
        $domain = $Matches[2]
        if ($local -notmatch '^[a-z0-9!#$%&''+/=^_`{|}~-]+(?:\.[a-z0-9!#$%&''+/=^_`{|}~-]+)*$') { return $false }
    }
    else {
        $site = $null
        if (-not [uri]::TryCreate($Location, [UriKind]::Absolute, [ref]$site) -or
            -not $site.IsWellFormedOriginalString() -or $site.Scheme -ne 'https' -or
            $site.HostNameType -ne [UriHostNameType]::Dns -or $site.UserInfo -or $site.Fragment -or
            $Location -match '^https://[^/]*@') { return $false }
        $domain = $site.Host
    }
    $label = '[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?'
    return $domain.Length -le 253 -and $domain -match "^$label(\.$label)+$"
}

function Get-PurviewRetentionBindingMatch {
    param($Bindings, [string]$Location, [string]$Workload)

    if ($Bindings -isnot [array]) { return 'Unknown' }
    # A display label or an ID from a different namespace cannot rule out a match.
    $locationGuid = Get-PurviewComplianceAssignedGuid -Value $Location
    if (-not $locationGuid -and $Workload -ne 'Exchange') {
        # AbsoluteUri omits the default HTTPS port. Keep the caller's spelling for output.
        $site = ([uri]$Location).AbsoluteUri.TrimEnd('/')
    }
    else { $site = $null }
    $result = 'None'
    foreach ($binding in $Bindings) {
        $aliases = @()
        if ($binding -is [string]) { $aliases = @($binding) }
        elseif ($binding -is [Collections.IDictionary] -or
            $binding.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject]) {
            $aliases = $binding.Name, $binding.ImmutableIdentity
        }
        $resolved = $false
        foreach ($alias in $aliases) {
            if ($alias -isnot [string] -or $alias -ne $alias.Trim() -or
                -not (Get-PurviewComplianceIdentifier -Value $alias)) { continue }
            if ([string]::Equals($alias, $Location, [StringComparison]::OrdinalIgnoreCase)) { return 'Explicit' }
            if ([string]::Equals($alias, 'All', [StringComparison]::OrdinalIgnoreCase)) {
                $resolved = $true
                if ($result -eq 'None') { $result = 'All' }
                continue
            }
            if (-not $locationGuid -and (Test-PurviewRetentionLiteral -Location $alias -Workload $Workload)) {
                if ($site -and [string]::Equals($site, ([uri]$alias).AbsoluteUri.TrimEnd('/'), [StringComparison]::OrdinalIgnoreCase)) {
                    return 'Explicit'
                }
                $resolved = $true
            }
            if ($locationGuid -and ($aliasGuid = Get-PurviewComplianceAssignedGuid -Value $alias)) {
                if ($locationGuid -eq $aliasGuid) { return 'Explicit' }
                $resolved = $true
            }
        }
        # Only an explicit match can override an unresolved binding.
        if (-not $resolved) { $result = 'Unknown' }
    }
    return $result
}

function Resolve-PurviewRetentionScope {
    param($Record, [string]$Workload, [string]$Location)

    $field = "${Workload}Location"
    $exception = Get-PurviewRetentionBindingMatch -Bindings $Record."${field}Exception" -Location $Location -Workload $Workload
    if ($exception -eq 'Explicit') { return 'Excluded' }
    if ($Record.AdaptiveScopeLocation -isnot [array]) { return 'Unknown' }
    if ($Record.AdaptiveScopeLocation.Length) { return 'Unsupported' }
    if ($exception -ne 'None') { return 'Unknown' }
    switch (Get-PurviewRetentionBindingMatch -Bindings $Record.$field -Location $Location -Workload $Workload) {
        'Explicit' { return 'IncludedExplicitly' }
        'All'      { return 'IncludedByAll' }
        'None'     { return 'NotIncluded' }
        default    { return 'Unknown' }
    }
}

function Resolve-PurviewPolicySharePointScope {
    param($Record, [string]$Site)

    # Use the SharePoint adaptive scopes and the Name field of each static binding.
    $scope = @{ AdaptiveScopeLocation = $Record.SharePointAdaptiveScopes }
    # Leave an invalid collection absent so a valid explicit exception still wins.
    :collection foreach ($field in 'SharePointLocationException', 'SharePointLocation') {
        if ($Record.$field -isnot [array]) { continue }
        $names = [Collections.Generic.List[string]]::new()
        foreach ($binding in $Record.$field) {
            if ($binding.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject] -or
                $binding.Workload -isnot [string] -or -not $binding.Workload.Equals('SharePoint') -or
                $binding.Name -isnot [string]) { continue collection }
            $names.Add($binding.Name)
        }
        $scope[$field] = $names.ToArray()
    }
    Resolve-PurviewRetentionScope -Record $scope -Location $Site -Workload SharePoint
}

function Get-PurviewRetentionPolicyName {
    param($Record)

    if (-not [string]::IsNullOrWhiteSpace($Record.Name)) { return $Record.Name }
    return $Record.DisplayName
}

function Assert-PurviewRetentionDetailIdentity {
    param($Policy, $Detail)

    $matched = $false
    $hasStableId = $false
    $matchedStableId = $false
    $invalid = 'Retention policy detail does not match the inventory.'
    foreach ($field in 'Name', 'Identity', 'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'Id', 'PolicyId') {
        if ($field -eq 'Name') {
            $expected = Get-PurviewRetentionPolicyName -Record $Policy
            $actual = Get-PurviewRetentionPolicyName -Record $Detail
        }
        elseif ($field -eq 'PolicyId') {
            $expected = Get-PurviewCompliancePolicyId -Record $Policy
            $actual = Get-PurviewCompliancePolicyId -Record $Detail
        }
        else {
            $expected = Get-PurviewComplianceIdentifier -Value $Policy.$field
            $actual = Get-PurviewComplianceIdentifier -Value $Detail.$field
        }
        # A non-GUID Identity can be a display name, as in pipeline identity resolution.
        $stable = $field -ne 'Name' -and ($field -ne 'Identity' -or (Get-PurviewComplianceAssignedGuid -Value $expected))
        if ($expected -and $stable) { $hasStableId = $true }
        if ($expected -and $actual) {
            if (-not [string]::Equals($expected, $actual, [StringComparison]::OrdinalIgnoreCase)) { throw $invalid }
            $matched = $true
            if ($stable) { $matchedStableId = $true }
        }
    }
    if (-not $matched -or ($hasStableId -and -not $matchedStableId)) { throw $invalid }
}

function Get-PurviewRetentionLocationAssessment {
    param([string]$Location, [string]$Workload, [string]$TenantId, [switch]$IncludePolicyStatus)

    $ErrorActionPreference = 'Stop'
    $guard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    $session = $script:purviewPortalSession
    $validate = @{
        ResourceIdProperty = 'PolicyId', 'PolicyGuid'
        ValidateRetentionIdentity = $true
        IncludeSourceField = $true
    }
    $request = New-PurviewUccAdminRequest -TenantId $TenantId `
        -RefererPath '/datalifecyclemanagement/microsoft365/retentionpolicies' `
        -ClientPage 'datalifecyclemanagementretentionpolicies@mip'
    $request.CmdletName = 'Get-RetentionCompliancePolicy'
    $request.PreserveJsonArray = $true
    $request.RequireHttp200 = $true

    try {
        $response = Invoke-PurviewRegisteredRoute -Name 'GetRetentionPolicy' -TenantId $TenantId -PreserveJsonArray -RequireHttp200 -ValidateJsonMemberNames
        Assert-PurviewConnectionNotDisconnected @guard
        $policies = @(Resolve-PurviewPolicyCollection -Response $response -ResourceName 'RetentionPolicy' `
                -ResultCodeMode Retention -InvalidMessage 'Invalid or incomplete retention policy collection.')
        if ($policies.Count -eq 0) { return }
        if ($policies.Count -gt 100) { throw 'Retention location lookup supports at most 100 policies.' }
        $targets = @(Resolve-PurviewCompliancePipelineIdentity -InputObject @{ value = $policies } @validate)

        # List bindings can be empty even for an all-mailboxes policy.
        $details = for ($i = 0; $i -lt $targets.Count; $i++) {
            Assert-PurviewConnectionNotDisconnected @guard
            if (-not [object]::ReferenceEquals($session, $script:purviewPortalSession)) { throw 'Session changed.' }
            $parameters = @{ Identity = $targets[$i].Identity; DistributionDetail = $true }
            $response = Invoke-PurviewAdminApiCommand @request -Parameters $parameters
            Assert-PurviewConnectionNotDisconnected @guard
            $detail = Resolve-PurviewPolicyCollection -Response $response -ResourceName 'RetentionPolicy' `
                -ResultCodeMode Retention -InvalidMessage 'Invalid or incomplete retention policy collection.' -Detail
            Assert-PurviewRetentionDetailIdentity -Policy $policies[$i] -Detail $detail
            $detail
        }
        $details = @($details)
        $null = Resolve-PurviewCompliancePipelineIdentity -InputObject @{ value = $details } @validate
        $results = for ($i = 0; $i -lt $policies.Count; $i++) {
            $row = [ordered]@{
                PSTypeName = 'PurviewPortal.RetentionPolicyLocationAssessment'
                Name = Get-PurviewRetentionPolicyName -Record $policies[$i]
                PolicyIdentity = $targets[$i].Identity
                Workload = $Workload
                Location = $Location
                Assessment = Resolve-PurviewRetentionScope -Record $details[$i] -Workload $Workload -Location $Location
            }
            if ($IncludePolicyStatus) {
                foreach ($field in 'Enabled', 'DistributionStatus', 'DistributionSyncStatus') {
                    $value = $details[$i].$field
                    if ($null -ne $value) {
                        $valid = if ($field -eq 'Enabled') { $value -is [bool] }
                        else {
                            $value -is [string] -and -not [string]::IsNullOrWhiteSpace($value) -and
                                $value -notmatch '[\p{Cc}\p{Zl}\p{Zp}]'
                        }
                        if (-not $valid) { throw "Invalid retention policy status field '$field'." }
                    }
                    $row[$field] = $value
                }
            }
            [pscustomobject]$row
        }
    }
    finally {
        Assert-PurviewConnectionNotDisconnected @guard
        if (-not [object]::ReferenceEquals($session, $script:purviewPortalSession)) { throw 'Session changed.' }
    }
    $results
}
