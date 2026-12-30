using namespace System.Management.Automation.Language

# These are individual operations, including the caller and path. Remove an entry
# alongside its replacement tests in docs/plans/architecture-recovery.md.
function Get-PurviewOwnershipException {
    $refresh = 'Update-PurviewConnectionSettings'
    $portal = 'internal/functions/PortalTransport.ps1'
    $records = 'internal/functions/DomainRecords.ps1'
    foreach ($kind in 'Portal', 'Proxy', 'Page') {
        $caller = 'Invoke-Purview{0}Request' -f $kind
        "internal/functions/$caller.ps1 $caller $refresh"
    }
    "$portal Get-PurviewPortalRequestHeader $refresh"
    "$portal Invoke-PurviewRegisteredRoute Get-PurviewConnection"
    "$records Resolve-PurviewInsiderRiskTenantId Get-PurviewConnection"
    "$records Assert-PurviewAuditReadConnection Get-PurviewConnection"
    "$records Find-PurviewAuditSearchJob Get-PurviewAuditSearchResult"
    'internal/functions/Invoke-PurviewServiceRequest.ps1 Invoke-PurviewServiceRequest Get-PurviewAccessToken'

    # HTTP dispatch and isolated authentication requests.
    $auth = 'internal/functions/AuthCommon.ps1'
    "$auth Get-PurviewGraphIdentityId Invoke-RestMethod"
    "$auth Invoke-PurviewIsolatedAuthRequest Invoke-RestMethod"
    "$auth Invoke-PurviewIsolatedAuthRequest Invoke-WebRequest"
    "$auth Resolve-PurviewTenantIdFromUsername Invoke-RestMethod"
    "$auth Resolve-PurviewTenantIdFromUsername Invoke-RestMethod"
    'internal/functions/Invoke-PurviewServiceRequest.ps1 Invoke-PurviewServiceRequest Invoke-WebRequest'
    'internal/functions/Invoke-PurviewSessionWebRequest.ps1 Invoke-PurviewSessionWebRequest Invoke-WebRequest'

    'internal/functions/Get-PurviewPageHeader.ps1 init $purviewPageHeaderProfiles'
    foreach ($variable in 'purviewRequestFrames', 'purviewSessionPrivateHeaders', 'purviewHeaderOwners') {
        'internal/functions/Invoke-PurviewSessionWebRequest.ps1 init $script:' + $variable
    }

    foreach ($route in 'GetMipSavedQueries', 'GetAuditRecords', 'GetAuditLogSearch',
        'GetPurviewClassificationType', 'GetDlpSetting', 'GetCopilotDataShareSettings',
        'GetAuditEnabled', 'GetPurviewDeviceOnboardingPackage', 'GetPurviewDeviceOffboardingPackage',
        'GetPurviewCatalogOverview') {
        $kind = if ($route -in 'GetMipSavedQueries', 'GetPurviewCatalogOverview') { 'comparison' } else { 'case' }
        "$portal Invoke-PurviewRegisteredRoute $kind $route"
    }
    foreach ($route in 'GetCachedRoles', 'GetSpaAuthCode', 'GetToken', 'GetToken') {
        "$portal Set-PurviewConnectionSettingsCore profile $route"
    }
}

function Get-PurviewRouteUse {
    param([StringConstantExpressionAst]$Literal)

    $parent = $Literal.Parent
    if ($parent -is [BinaryExpressionAst] -and $parent.Operator -eq 'Ieq' -and
        $parent.Left.Extent.Text -eq '$Name' -and $parent.Parent.Parent.Parent -is [IfStatementAst]) {
        return 'comparison'
    }
    if ($parent -is [ArrayLiteralAst] -and $parent.Parent.Operator -eq 'Iin' -and
        $parent.Parent.Left.Extent.Text -eq '$_') {
        $parent = $parent.Parent
        while ($parent -and $parent -isnot [ScriptBlockExpressionAst]) { $parent = $parent.Parent }
        $parent = $parent.Parent
    }
    if ($parent -is [SwitchStatementAst] -and $parent.Condition.Extent.Text -eq '$Name') { return 'case' }
    if ($parent.Parent.Parent -is [HashtableAst]) {
        foreach ($entry in $parent.Parent.Parent.KeyValuePairs) {
            if ($entry.Item1.Value -eq 'Name' -and $entry.Item2 -eq $parent.Parent) { return 'profile' }
        }
    }
    return 'literal'
}

function Test-PurviewLocalCall {
    param([CommandAst]$Call, [string]$Name)
    # A declaration in a sibling function or a conditional is not a local binding.
    for ($scope = $Call.Parent; $scope; $scope = $scope.Parent) {
        if ($scope -is [ScriptBlockAst] -and $scope.Parent -is [FunctionDefinitionAst]) {
            foreach ($block in $scope.BeginBlock, $scope.ProcessBlock, $scope.EndBlock) {
                foreach ($statement in $block.Statements) {
                    if ($statement -is [FunctionDefinitionAst] -and $statement.Name -eq $Name -and
                        $statement.Extent.EndOffset -le $Call.Extent.StartOffset) { return $true }
                }
            }
        }
    }
    return $false
}

function Find-PurviewOwnershipViolation {
    param([hashtable]$Scripts, [string[]]$Exceptions = @())

    $owners = @{}
    $aliases = @{}
    $remaining = [Collections.Generic.List[string]]::new()
    foreach ($exception in $Exceptions) { $remaining.Add($exception) }

    foreach ($path in $Scripts.Keys) {
        $ast = $Scripts[$path]
        if ($ast.UsingStatements.Count -or $ast.BeginBlock -or $ast.ProcessBlock -or $ast.ParamBlock -or
            $ast.DynamicParamBlock -or $ast.CleanBlock -or $ast.EndBlock.Traps) {
            "$path has file-level declarations incompatible with consolidation"
        }
        foreach ($definition in $ast.EndBlock.Statements) {
            if ($definition -isnot [FunctionDefinitionAst]) {
                if ($definition -is [AssignmentStatementAst] -and $definition.Operator -eq 'Equals' -and
                    $remaining.Remove("$path init $($definition.Left.Extent.Text)")) { continue }
                "$path at line $($definition.Extent.StartLineNumber) has unexpected import-time code"
                continue
            }
            $name = $definition.Name
            if ($owners.ContainsKey($name)) { "$path duplicates $name from $($owners[$name])" }
            $owners[$name] = $path
            foreach ($attribute in $definition.Body.ParamBlock.Attributes) {
                if ($attribute.TypeName.Name -in 'Alias', 'AliasAttribute') {
                    foreach ($argument in $attribute.PositionalArguments) {
                        if ($aliases.ContainsKey($argument.Value)) { "$path duplicates alias $($argument.Value)" }
                        $aliases[$argument.Value] = $name
                    }
                }
            }
        }
    }
    foreach ($alias in $aliases.Keys) {
        if ($owners.ContainsKey($alias)) { "Alias $alias shadows a module command" }
    }

    $domains = 'internal/functions/PolicyReport.ps1', 'internal/functions/RetentionLocation.ps1'
    $projectionCalls = 'Resolve-PurviewPolicyCollection', 'Get-PurviewComplianceAssignedGuid',
        'Test-PurviewPolicyReportDate', 'Test-PurviewRecordIdentity'

    foreach ($path in $Scripts.Keys) {
        $internal = $path -like 'internal/functions/*'
        foreach ($definition in $Scripts[$path].EndBlock.Statements) {
            if ($definition -isnot [FunctionDefinitionAst]) { continue }
            $caller = $definition.Name
            $source = "$path $caller"
            foreach ($call in $definition.Body.FindAll({ $args[0] -is [CommandAst] }, $true)) {
                $name = $call.GetCommandName()
                $location = "$source at line $($call.Extent.StartLineNumber)"
                if (!$name) {
                    if ($path -eq $domains[0]) { "$location uses computed dispatch in a projection" }
                    continue
                }
                $target = ($name -split '\\')[-1]
                if ($aliases.ContainsKey($target)) { $target = $aliases[$target] }
                if ($target -in 'Invoke-WebRequest', 'Invoke-RestMethod', 'iwr', 'irm') {
                    if (!$remaining.Remove("$source $target")) { "$location directly calls HTTP via $target" }
                    continue
                }
                if ($target -notmatch '^[a-z]+-Purview') {
                    if ($path -eq $domains[0]) { "$location calls unexpected projection dependency $target" }
                    continue
                }
                if ($name -eq $target -and (Test-PurviewLocalCall -Call $call -Name $target)) { continue }
                $owner = $owners[$target]
                if (!$owner) { "$location calls missing command $target" }
                elseif ($internal -and $owner -like 'functions/*') {
                    if (!$remaining.Remove("$source $target")) { "$location calls public command $target" }
                }
                elseif ($internal -and $owner -in $domains -and $owner -ne $path) {
                    "$location calls $target in $owner"
                }
                elseif ($path -eq $domains[0] -and $target -notin $projectionCalls) {
                    "$location calls unexpected projection dependency $target"
                }
            }

            # Literal getter names in change splats refer to PowerShell commands.
            # Remote ReadbackCmdlet strings and calculated getters have separate contracts.
            foreach ($table in $definition.Body.FindAll({ $args[0] -is [HashtableAst] }, $true)) {
                foreach ($pair in $table.KeyValuePairs) {
                    if ($pair.Item1.Value -ne 'ReadbackGetter') { continue }
                    if ($pair.Item2 -isnot [PipelineAst]) { continue }
                    $value = $pair.Item2.GetPureExpression()
                    if ($value -is [StringConstantExpressionAst] -and $owners[$value.Value] -notlike 'functions/*') {
                        "$source names missing public ReadbackGetter $($value.Value)"
                    }
                }
            }

            if ($path -notmatch '^internal/functions/(PortalTransport|Invoke-Purview(Portal|Proxy|Page|Service|SessionWeb)Request)\.ps1$') { continue }
            foreach ($branch in $definition.Body.FindAll({ $args[0] -is [SwitchStatementAst] }, $true)) {
                if ($caller -ne 'Invoke-PurviewRegisteredRoute' -or
                    $branch.Condition.Extent.Text -notin '$Name', '[string]$route.surface') {
                    "$source contains an unreviewed transport switch"
                }
            }
            foreach ($literal in $definition.Body.FindAll({ $args[0] -is [StringConstantExpressionAst] }, $true)) {
                if ($literal.Parent -is [MemberExpressionAst]) { continue }
                if ($caller -eq 'Restore-PurviewJsonName' -and $literal.Value -ceq 'SearchId') { continue }
                if ($literal.Value -cnotmatch '^(Get|Set|New|Remove|Search|Test|Invoke|Update)[A-Z]\w+$') { continue }
                $kind = Get-PurviewRouteUse $literal
                if (!$remaining.Remove("$source $kind $($literal.Value)")) {
                    "$source selects feature route $($literal.Value)"
                }
            }
        }
    }
    foreach ($unused in $remaining) { "Unused ownership exception $unused" }
}
