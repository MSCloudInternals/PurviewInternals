Set-StrictMode -Version 1.0

function ConvertTo-PurviewSurfaceOrderedData {
    param(
        [Parameter(ValueFromPipeline)]
        $InputObject
    )

    process {
        if ($null -eq $InputObject) {
            return $null
        }

        if ($InputObject -is [System.Collections.IDictionary]) {
            $ordered = [ordered]@{}
            foreach ($key in $InputObject.Keys) {
                $ordered[$key] = ConvertTo-PurviewSurfaceOrderedData -InputObject $InputObject[$key]
            }

            return $ordered
        }

        if ($InputObject -is [pscustomobject]) {
            $ordered = [ordered]@{}
            foreach ($property in $InputObject.PSObject.Properties) {
                $ordered[$property.Name] = ConvertTo-PurviewSurfaceOrderedData -InputObject $property.Value
            }

            return $ordered
        }

        if (($InputObject -is [System.Collections.IEnumerable]) -and -not ($InputObject -is [string])) {
            $items = @()
            foreach ($item in $InputObject) {
                $items += ,(ConvertTo-PurviewSurfaceOrderedData -InputObject $item)
            }

            return ,$items
        }

        return $InputObject
    }
}

function Test-PurviewSurfaceProperty {
    param(
        $InputObject,

        [Parameter(Mandatory)]
        [string]$Name
    )

    if ($null -eq $InputObject) {
        return $false
    }

    if ($InputObject -is [System.Collections.IDictionary]) {
        return $InputObject.Contains($Name)
    }

    return $InputObject.PSObject.Properties.Name -contains $Name
}

function Get-PurviewSurfacePropertyValue {
    param(
        $InputObject,

        [Parameter(Mandatory)]
        [string]$Name
    )

    if (-not (Test-PurviewSurfaceProperty -InputObject $InputObject -Name $Name)) {
        return $null
    }

    if ($InputObject -is [System.Collections.IDictionary]) {
        return ,$InputObject[$Name]
    }

    return ,$InputObject.$Name
}

function Resolve-PurviewSurfaceTemplateString {
    param(
        [AllowEmptyString()]
        [string]$Value,

        [Parameter(Mandatory)]
        [hashtable]$PlaceholderValues
    )

    $resolvedValue = $Value
    foreach ($placeholderName in @($PlaceholderValues.Keys)) {
        $resolvedValue = $resolvedValue.Replace("{$placeholderName}", [string]$PlaceholderValues[$placeholderName])
    }

    return $resolvedValue
}

function Resolve-PurviewSurfaceTemplateValue {
    param(
        $InputObject,

        [Parameter(Mandatory)]
        [hashtable]$PlaceholderValues
    )

    if ($null -eq $InputObject) {
        return $null
    }

    if ($InputObject -is [string]) {
        return Resolve-PurviewSurfaceTemplateString -Value $InputObject -PlaceholderValues $PlaceholderValues
    }

    if ($InputObject -is [System.Collections.IDictionary]) {
        $resolved = [ordered]@{}
        foreach ($key in $InputObject.Keys) {
            $resolved[$key] = Resolve-PurviewSurfaceTemplateValue -InputObject $InputObject[$key] -PlaceholderValues $PlaceholderValues
        }

        return $resolved
    }

    if ($InputObject -is [pscustomobject]) {
        $resolved = [ordered]@{}
        foreach ($property in $InputObject.PSObject.Properties) {
            $resolved[$property.Name] = Resolve-PurviewSurfaceTemplateValue -InputObject $property.Value -PlaceholderValues $PlaceholderValues
        }

        return [pscustomobject]$resolved
    }

    if (($InputObject -is [System.Collections.IEnumerable]) -and -not ($InputObject -is [string])) {
        $items = @()
        foreach ($item in $InputObject) {
            $items += ,(Resolve-PurviewSurfaceTemplateValue -InputObject $item -PlaceholderValues $PlaceholderValues)
        }

        return ,$items
    }

    return $InputObject
}

function Get-PurviewSurfaceRegistryPath {
    param(
        [Parameter()]
        [string]$RepositoryRoot
    )

    if ([string]::IsNullOrWhiteSpace($RepositoryRoot)) {
        $RepositoryRoot = Split-Path -Parent $PSScriptRoot
    }

    return Join-Path $RepositoryRoot 'build\metadata\purview-surface-registry.json'
}

function Import-PurviewSurfaceRegistry {
    param(
        [Parameter()]
        [string]$RepositoryRoot,

        [Parameter()]
        [string]$RegistryPath
    )

    if ([string]::IsNullOrWhiteSpace($RegistryPath)) {
        $RegistryPath = Get-PurviewSurfaceRegistryPath -RepositoryRoot $RepositoryRoot
    }

    if (-not (Test-Path -LiteralPath $RegistryPath)) {
        throw "Purview surface registry was not found at '$RegistryPath'."
    }

    return (Get-Content -LiteralPath $RegistryPath -Raw).TrimStart([char]0xFEFF) | ConvertFrom-Json -Depth 100
}

function Get-PurviewSurfacePlaceholderValues {
    param(
        [string]$TenantId,

        [string]$ClientVersion,

        [hashtable]$PlaceholderValues
    )

    $resolvedClientVersion = if (-not [string]::IsNullOrWhiteSpace($ClientVersion)) { $ClientVersion } else { '1.0.2774.1' }
    $resolvedTenantId = if (-not [string]::IsNullOrWhiteSpace($TenantId)) { $TenantId } else { '11111111-1111-1111-1111-111111111111' }
    $resolvedReportDate = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [System.Globalization.CultureInfo]::InvariantCulture)
    $resolvedReportTimestamp = [datetime]::ParseExact($resolvedReportDate, 'yyyy-MM-ddTHH:mm:ss.fffZ', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal)
    $resolvedActivityExplorerStartTime = $resolvedReportTimestamp.AddDays(-1).ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [System.Globalization.CultureInfo]::InvariantCulture)
    $resolvedActivityExplorerEndTime = $resolvedReportTimestamp.ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [System.Globalization.CultureInfo]::InvariantCulture)
    $resolvedRecommendationStartTime = $resolvedReportTimestamp.AddDays(-31).ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [System.Globalization.CultureInfo]::InvariantCulture)
    $resolvedRecommendationEndTime = $resolvedReportTimestamp.ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [System.Globalization.CultureInfo]::InvariantCulture)
    $resolvedOversharingFilter = "PurviewAIScenario eq 'P4AIAdhocQuery13' and appCategories eq 'Copilot' and appIdentities eq 'Copilot.MicrosoftCopilot,Copilot.M365Copilot'"
    $resolvedComplianceFilter = "PurviewAIScenario eq 'P4AIAdhocQuery14' and HostNames eq '' and SensitiveInfoTypes eq 'None'"
    $resolvedDataLeakFilter = "PurviewAIScenario eq 'P4AIAdhocQuery15' and HostNames eq '' and SensitiveInfoTypes eq 'None'"

    $values = @{
        TenantId                         = $resolvedTenantId
        EncodedTenantId                  = [uri]::EscapeDataString($resolvedTenantId)
        ClientVersion                    = $resolvedClientVersion
        ClientRequestId                  = '00000000-0000-0000-0000-000000000000'
        ClientPage                       = '/'
        TabVisibility                    = 'visible'
        PortalHost                       = 'purview.microsoft.com'
        ReportDate                       = $resolvedReportDate
        EncodedReportDate                = [uri]::EscapeDataString($resolvedReportDate)
        ActivityExplorerStartTime        = $resolvedActivityExplorerStartTime
        EncodedActivityExplorerStartTime = [uri]::EscapeDataString($resolvedActivityExplorerStartTime)
        ActivityExplorerEndTime          = $resolvedActivityExplorerEndTime
        EncodedActivityExplorerEndTime   = [uri]::EscapeDataString($resolvedActivityExplorerEndTime)
        RecommendationStartTime          = $resolvedRecommendationStartTime
        EncodedRecommendationStartTime   = [uri]::EscapeDataString($resolvedRecommendationStartTime)
        RecommendationEndTime            = $resolvedRecommendationEndTime
        EncodedRecommendationEndTime     = [uri]::EscapeDataString($resolvedRecommendationEndTime)
        PurviewForAIOversharingFilter    = $resolvedOversharingFilter
        EncodedPurviewForAIOversharingFilter = [uri]::EscapeDataString($resolvedOversharingFilter)
        PurviewForAIComplianceFilter     = $resolvedComplianceFilter
        EncodedPurviewForAIComplianceFilter = [uri]::EscapeDataString($resolvedComplianceFilter)
        PurviewForAIDataLeakFilter       = $resolvedDataLeakFilter
        EncodedPurviewForAIDataLeakFilter = [uri]::EscapeDataString($resolvedDataLeakFilter)
    }

    if ($PlaceholderValues) {
        foreach ($entry in @($PlaceholderValues.GetEnumerator())) {
            $values[$entry.Key] = $entry.Value
        }
    }

    return $values
}

function ConvertTo-PurviewCapturePlanIds {
    param(
        [AllowEmptyCollection()]
        [string[]]$PlanIds
    )

    # pwsh -File passes a comma-separated selection as a single array element.
    if ($null -ne $PlanIds -and $PlanIds.Count -gt 0) {
        $PlanIds = @($PlanIds -split ',' | ForEach-Object { $_.Trim() })
    }

    return ,$PlanIds
}

function Get-PurviewSurfacePlanRecords {
    param(
        [Parameter(Mandatory)]
        $Registry,

        [AllowEmptyCollection()]
        [string[]]$PlanIds
    )

    $plans = @($Registry.PlaywrightPlans)
    if ($null -eq $PlanIds -or $PlanIds.Count -eq 0) {
        return $plans
    }

    $unknownPlanIds = @($PlanIds | Where-Object { $_ -notin $plans.Id })
    if ($unknownPlanIds.Count -gt 0) {
        throw "Unknown Purview plan ID(s): '$($unknownPlanIds -join "', '")'."
    }

    return @($plans | Where-Object { $_.Id -in $PlanIds })
}

function Get-PurviewSurfaceResolvedHeaderProfiles {
    param(
        [Parameter(Mandatory)]
        $Registry,

        [Parameter(Mandatory)]
        [hashtable]$PlaceholderValues
    )

    $profiles = @{}
    foreach ($profile in @($Registry.HeaderProfiles)) {
        $profileHeaders = [ordered]@{}
        $resolvedHeaders = Resolve-PurviewSurfaceTemplateValue -InputObject $profile.Headers -PlaceholderValues $PlaceholderValues
        foreach ($headerEntry in @($resolvedHeaders.PSObject.Properties)) {
            $profileHeaders[$headerEntry.Name] = $headerEntry.Value
        }

        $profiles[[string]$profile.Name] = $profileHeaders
    }

    return $profiles
}

function Get-PurviewSurfaceResolvedRequestHeaders {
    param(
        [Parameter(Mandatory)]
        $Request,

        [Parameter(Mandatory)]
        [hashtable]$ResolvedProfiles,

        [Parameter(Mandatory)]
        [hashtable]$PlaceholderValues
    )

    $headers = [ordered]@{}

    $headerProfileName = if (Test-PurviewSurfaceProperty -InputObject $Request -Name 'HeaderProfile') {
        [string](Get-PurviewSurfacePropertyValue -InputObject $Request -Name 'HeaderProfile')
    }
    else {
        $null
    }

    if (-not [string]::IsNullOrWhiteSpace($headerProfileName)) {
        foreach ($entry in @($ResolvedProfiles[$headerProfileName].GetEnumerator())) {
            $headers[$entry.Key] = $entry.Value
        }
    }

    if (Test-PurviewSurfaceProperty -InputObject $Request -Name 'Headers') {
        $resolvedRequestHeaders = Resolve-PurviewSurfaceTemplateValue -InputObject (Get-PurviewSurfacePropertyValue -InputObject $Request -Name 'Headers') -PlaceholderValues $PlaceholderValues
        if ($resolvedRequestHeaders -is [System.Collections.IDictionary]) {
            foreach ($entry in @($resolvedRequestHeaders.GetEnumerator())) {
                $headers[$entry.Key] = $entry.Value
            }
        }
        else {
            foreach ($entry in @($resolvedRequestHeaders.PSObject.Properties)) {
                $headers[$entry.Name] = $entry.Value
            }
        }
    }

    return $headers
}

function New-PurviewSurfaceValidationIssue {
    param(
        [Parameter(Mandatory)]
        [string]$Code,

        [Parameter(Mandatory)]
        [string]$Message
    )

    return [pscustomobject]@{
        Code    = $Code
        Message = $Message
    }
}

function Assert-PurviewSurfaceRegistry {
    param(
        [Parameter(Mandatory)]
        $Registry
    )

    $issues = [System.Collections.Generic.List[object]]::new()

    if (-not $Registry.portalHost) {
        $issues.Add((New-PurviewSurfaceValidationIssue -Code 'MissingPortalHost' -Message 'portalHost is required.')) | Out-Null
    }

    if (-not $Registry.trackedPrefixes -or $Registry.trackedPrefixes.Count -eq 0) {
        $issues.Add((New-PurviewSurfaceValidationIssue -Code 'MissingTrackedPrefixes' -Message 'trackedPrefixes must contain at least one prefix.')) | Out-Null
    }

    if (-not $Registry.routes -or $Registry.routes.Count -eq 0) {
        $issues.Add((New-PurviewSurfaceValidationIssue -Code 'MissingRoutes' -Message 'At least one route entry is required.')) | Out-Null
    }
    else {
        foreach ($duplicatePath in @($Registry.routes | Group-Object path | Where-Object Count -gt 1)) {
            $issues.Add((New-PurviewSurfaceValidationIssue -Code 'DuplicateRoutePath' -Message ("Route path '{0}' is duplicated." -f $duplicatePath.Name))) | Out-Null
        }
    }

    if (-not $Registry.PlaywrightPlans -or $Registry.PlaywrightPlans.Count -eq 0) {
        $issues.Add((New-PurviewSurfaceValidationIssue -Code 'MissingPlaywrightPlans' -Message 'At least one Playwright plan is required.')) | Out-Null
    }
    else {
        foreach ($duplicatePlanId in @($Registry.PlaywrightPlans | Group-Object Id | Where-Object Count -gt 1)) {
            $issues.Add((New-PurviewSurfaceValidationIssue -Code 'DuplicatePlaywrightPlanId' -Message ("Playwright plan id '{0}' is duplicated." -f $duplicatePlanId.Name))) | Out-Null
        }
    }

    $knownHeaderProfiles = @($Registry.HeaderProfiles | ForEach-Object { [string]$_.Name })
    foreach ($plan in @($Registry.PlaywrightPlans)) {
        foreach ($group in @($plan.Groups)) {
            foreach ($request in @($group.Requests)) {
                if ($request.PathTemplate -match '/InvokeCommand(?:[/?#]|$)' -or $request.Body.CmdletInput) {
                    $cmdlet = $request.Body.CmdletInput
                    if ($request.Method -cne 'POST' -or $cmdlet.CmdletName -isnot [string] -or
                        $cmdlet.CmdletName -notmatch '^Get-[A-Za-z0-9]+\z' -or
                        @($request.Body.PSObject.Properties).Count -ne 1 -or @($cmdlet.PSObject.Properties).Count -ne 1) {
                        $issues.Add((New-PurviewSurfaceValidationIssue -Code 'UnsafeAdminReplay' -Message "Request '$($request.Name)' must specify a parameterless Get cmdlet."))
                    }
                }

                $headerProfileName = if (Test-PurviewSurfaceProperty -InputObject $request -Name 'HeaderProfile') {
                    [string](Get-PurviewSurfacePropertyValue -InputObject $request -Name 'HeaderProfile')
                }
                else {
                    $null
                }

                if (-not [string]::IsNullOrWhiteSpace($headerProfileName) -and $headerProfileName -notin $knownHeaderProfiles) {
                    $issues.Add((New-PurviewSurfaceValidationIssue -Code 'UnknownHeaderProfile' -Message ("Request '{0}' references unknown header profile '{1}'." -f [string]$request.Name, $headerProfileName))) | Out-Null
                }
            }
        }
    }

    $knownPlanIds = @($Registry.PlaywrightPlans | ForEach-Object { [string]$_.Id })
    foreach ($route in @($Registry.DiscoveryRoutes)) {
        foreach ($planId in @($route.PlanIds)) {
            if ($planId -notin $knownPlanIds) {
                $issues.Add((New-PurviewSurfaceValidationIssue -Code 'UnknownPlanReference' -Message ("Discovery route '{0}' references unknown plan id '{1}'." -f [string]$route.Name, [string]$planId))) | Out-Null
            }
        }
    }

    if ($issues.Count -gt 0) {
        $message = ($issues | ForEach-Object { "[{0}] {1}" -f $_.Code, $_.Message }) -join [Environment]::NewLine
        throw "Purview surface registry validation failed.$([Environment]::NewLine)$message"
    }

    return $true
}

function Get-PurviewSurfaceRegistry {
    param(
        [Parameter()]
        [string]$RepositoryRoot,

        [Parameter()]
        [string]$RegistryPath
    )

    $registry = Import-PurviewSurfaceRegistry -RepositoryRoot $RepositoryRoot -RegistryPath $RegistryPath
    $null = Assert-PurviewSurfaceRegistry -Registry $registry
    return $registry
}

function Test-PurviewSurfaceRegistry {
    param(
        [Parameter()]
        [string]$RepositoryRoot,

        [Parameter()]
        [string]$RegistryPath
    )

    $issues = @()
    try {
        $null = Get-PurviewSurfaceRegistry -RepositoryRoot $RepositoryRoot -RegistryPath $RegistryPath
    }
    catch {
        $issues += $_.Exception.Message -split [Environment]::NewLine | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object {
            [pscustomobject]@{
                Code    = 'ValidationError'
                Message = $_
            }
        }
    }

    return [pscustomobject]@{
        IsValid = ($issues.Count -eq 0)
        Issues  = @($issues)
    }
}

function Get-PurviewSurfaceKnownRequests {
    param(
        [Parameter(Mandatory)]
        $Registry,

        [AllowEmptyCollection()]
        [string[]]$PlanIds
    )

    $knownRequests = [System.Collections.Generic.List[object]]::new()
    foreach ($plan in @(Get-PurviewSurfacePlanRecords -Registry $Registry -PlanIds $PlanIds)) {
        foreach ($group in @($plan.Groups)) {
            foreach ($request in @($group.Requests)) {
                $knownRequests.Add([ordered]@{
                        PlanId       = [string]$plan.Id
                        GroupName    = [string]$group.Name
                        Name         = [string]$request.Name
                        PathTemplate = [string]$request.PathTemplate
                        Method       = if (Test-PurviewSurfaceProperty -InputObject $request -Name 'Method') { [string]$request.Method } else { 'GET' }
                    }) | Out-Null
            }
        }
    }

    return @($knownRequests.ToArray())
}

function New-PurviewBrowserCapturePlan {
    param(
        [string]$RepositoryRoot,

        [string]$RegistryPath,

        [AllowEmptyCollection()]
        [string[]]$PlanIds,

        [string]$TenantId,

        [string]$ClientVersion,

        [hashtable]$DefaultHeaders,

        [hashtable]$PlaceholderValues
    )

    $registry = Get-PurviewSurfaceRegistry -RepositoryRoot $RepositoryRoot -RegistryPath $RegistryPath
    $plans = Get-PurviewSurfacePlanRecords -Registry $registry -PlanIds $PlanIds
    $resolvedPlaceholderValues = Get-PurviewSurfacePlaceholderValues -TenantId $TenantId -ClientVersion $ClientVersion -PlaceholderValues $PlaceholderValues
    $resolvedProfiles = Get-PurviewSurfaceResolvedHeaderProfiles -Registry $registry -PlaceholderValues $resolvedPlaceholderValues
    $defaultHeaderValues = if ($DefaultHeaders) { ConvertTo-PurviewSurfaceOrderedData -InputObject $DefaultHeaders } else { [ordered]@{} }

    $browserPlan = [ordered]@{
        GeneratedAt     = (Get-Date).ToUniversalTime().ToString('o')
        PortalHost      = [string]$registry.portalHost
        TenantId        = [string]$resolvedPlaceholderValues.TenantId
        PlanIds         = @($plans | ForEach-Object { [string]$_.Id })
        TrackedPrefixes = @($registry.trackedPrefixes)
        DefaultHeaders  = $defaultHeaderValues
        EntryUris       = @($plans | ForEach-Object { [string]$_.EntryUri } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
        MutationFlows   = @()
        Requests        = [ordered]@{}
    }

    foreach ($plan in $plans) {
        if (Test-PurviewSurfaceProperty -InputObject $plan -Name 'MutationFlows') {
            foreach ($flow in @($plan.MutationFlows)) {
                $resolvedFlow = Resolve-PurviewSurfaceTemplateValue -InputObject $flow -PlaceholderValues $resolvedPlaceholderValues
                $flowRecord = ConvertTo-PurviewSurfaceOrderedData -InputObject $resolvedFlow
                $flowRecord.PlanId = [string]$plan.Id
                if (-not $flowRecord.Contains('EntryUri') -or [string]::IsNullOrWhiteSpace([string]$flowRecord.EntryUri)) {
                    $flowRecord.EntryUri = [string]$plan.EntryUri
                }

                $browserPlan.MutationFlows += $flowRecord
            }
        }

        foreach ($group in @($plan.Groups)) {
            if (-not $browserPlan.Requests.Contains($group.Name)) {
                $browserPlan.Requests[$group.Name] = @()
            }

            foreach ($request in @($group.Requests)) {
                $resolvedRequest = Resolve-PurviewSurfaceTemplateValue -InputObject $request -PlaceholderValues $resolvedPlaceholderValues
                $requestRecord = [ordered]@{
                    Name      = [string](Get-PurviewSurfacePropertyValue -InputObject $resolvedRequest -Name 'Name')
                    Path      = [string](Get-PurviewSurfacePropertyValue -InputObject $resolvedRequest -Name 'PathTemplate')
                    Method    = if (Test-PurviewSurfaceProperty -InputObject $resolvedRequest -Name 'Method') { [string](Get-PurviewSurfacePropertyValue -InputObject $resolvedRequest -Name 'Method') } else { 'GET' }
                    TimeoutMs = if (Test-PurviewSurfaceProperty -InputObject $resolvedRequest -Name 'TimeoutMs') { [int](Get-PurviewSurfacePropertyValue -InputObject $resolvedRequest -Name 'TimeoutMs') } else { 20000 }
                    PlanId    = [string]$plan.Id
                }

                if (Test-PurviewSurfaceProperty -InputObject $resolvedRequest -Name 'Body') {
                    $requestRecord.Body = ConvertTo-PurviewSurfaceOrderedData -InputObject (Get-PurviewSurfacePropertyValue -InputObject $resolvedRequest -Name 'Body')
                }

                if (Test-PurviewSurfaceProperty -InputObject $resolvedRequest -Name 'ContentType') {
                    $requestRecord.ContentType = [string](Get-PurviewSurfacePropertyValue -InputObject $resolvedRequest -Name 'ContentType')
                }

                if (Test-PurviewSurfaceProperty -InputObject $resolvedRequest -Name 'Resource') {
                    $requestRecord.Resource = [string](Get-PurviewSurfacePropertyValue -InputObject $resolvedRequest -Name 'Resource')
                }

                if (Test-PurviewSurfaceProperty -InputObject $resolvedRequest -Name 'ServiceType') {
                    $requestRecord.ServiceType = [string](Get-PurviewSurfacePropertyValue -InputObject $resolvedRequest -Name 'ServiceType')
                }

                $headers = Get-PurviewSurfaceResolvedRequestHeaders -Request $resolvedRequest -ResolvedProfiles $resolvedProfiles -PlaceholderValues $resolvedPlaceholderValues
                if ($headers.Count -gt 0) {
                    $requestRecord.Headers = ConvertTo-PurviewSurfaceOrderedData -InputObject $headers
                }

                $browserPlan.Requests[$group.Name] += $requestRecord
            }
        }
    }

    return $browserPlan
}

function New-PurviewDiscoveryPlan {
    param(
        [string]$RepositoryRoot,

        [string]$RegistryPath,

        [AllowEmptyCollection()]
        [string[]]$PlanIds,

        [string]$TenantId
    )

    $registry = Get-PurviewSurfaceRegistry -RepositoryRoot $RepositoryRoot -RegistryPath $RegistryPath
    $knownRequests = Get-PurviewSurfaceKnownRequests -Registry $registry -PlanIds $PlanIds
    $routes = [System.Collections.Generic.List[object]]::new()

    foreach ($route in @($registry.DiscoveryRoutes)) {
        if ($PlanIds -and $PlanIds.Count -gt 0 -and -not (@($route.PlanIds) | Where-Object { $_ -in $PlanIds })) {
            continue
        }

        $routeRecord = [ordered]@{
            Name       = [string](Get-PurviewSurfacePropertyValue -InputObject $route -Name 'Name')
            Route      = [string](Get-PurviewSurfacePropertyValue -InputObject $route -Name 'Route')
            EntryUri   = if (Test-PurviewSurfaceProperty -InputObject $route -Name 'EntryUri') { [string](Get-PurviewSurfacePropertyValue -InputObject $route -Name 'EntryUri') } else { "https://$($registry.portalHost)/" }
            PlanIds    = @($route.PlanIds)
            WaitMs     = if (Test-PurviewSurfaceProperty -InputObject $route -Name 'WaitMs') { [int](Get-PurviewSurfacePropertyValue -InputObject $route -Name 'WaitMs') } else { 3000 }
            Metadata   = [ordered]@{
                DisplayName = if (Test-PurviewSurfaceProperty -InputObject $route -Name 'DisplayName') { [string](Get-PurviewSurfacePropertyValue -InputObject $route -Name 'DisplayName') } else { [string](Get-PurviewSurfacePropertyValue -InputObject $route -Name 'Name') }
                Workload    = if (Test-PurviewSurfaceProperty -InputObject $route -Name 'Workload') { [string](Get-PurviewSurfacePropertyValue -InputObject $route -Name 'Workload') } else { 'Unknown' }
                Surface     = if (Test-PurviewSurfaceProperty -InputObject $route -Name 'Surface') { [string](Get-PurviewSurfacePropertyValue -InputObject $route -Name 'Surface') } else { 'Portal' }
                Notes       = if (Test-PurviewSurfaceProperty -InputObject $route -Name 'Notes') { [string](Get-PurviewSurfacePropertyValue -InputObject $route -Name 'Notes') } else { $null }
            }
        }

        $routes.Add($routeRecord) | Out-Null
    }

    return [ordered]@{
        GeneratedAt     = (Get-Date).ToUniversalTime().ToString('o')
        TenantId        = $TenantId
        PortalHost      = [string]$registry.portalHost
        PlanIds         = @($PlanIds)
        TrackedPrefixes = @($registry.trackedPrefixes)
        Routes          = @($routes.ToArray())
        KnownRequests   = @($knownRequests)
    }
}

function Export-PurviewBrowserCapturePlan {
    param(
        [Parameter(Mandatory)]
        [string]$OutputPath,

        [string]$RepositoryRoot,

        [string]$RegistryPath,

        [AllowEmptyCollection()]
        [string[]]$PlanIds,

        [string]$TenantId,

        [string]$ClientVersion
    )

    $plan = New-PurviewBrowserCapturePlan -RepositoryRoot $RepositoryRoot -RegistryPath $RegistryPath -PlanIds $PlanIds -TenantId $TenantId -ClientVersion $ClientVersion
    $parentPath = Split-Path -Path $OutputPath -Parent
    if ($parentPath) {
        $null = New-Item -Path $parentPath -ItemType Directory -Force
    }
    $plan | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $OutputPath -Encoding UTF8
    return $plan
}

function Export-PurviewDiscoveryPlan {
    param(
        [Parameter(Mandatory)]
        [string]$OutputPath,

        [string]$RepositoryRoot,

        [string]$RegistryPath,

        [AllowEmptyCollection()]
        [string[]]$PlanIds,

        [string]$TenantId
    )

    $plan = New-PurviewDiscoveryPlan -RepositoryRoot $RepositoryRoot -RegistryPath $RegistryPath -PlanIds $PlanIds -TenantId $TenantId
    $parentPath = Split-Path -Path $OutputPath -Parent
    if ($parentPath) {
        $null = New-Item -Path $parentPath -ItemType Directory -Force
    }
    $plan | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $OutputPath -Encoding UTF8
    return $plan
}
