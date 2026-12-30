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
    "internal/functions/AuditSearch.ps1 Find-PurviewAuditSearchJob Get-PurviewAuditSearchResult"
    'internal/functions/Invoke-PurviewServiceRequest.ps1 Invoke-PurviewServiceRequest Get-PurviewAccessToken'

    $admin = 'internal/functions/ComplianceAdmin.ps1'
    "$admin Get-PurviewAdminResourceChange getter " + '"Get-$($Command.Noun)"'
    "$admin Get-PurviewMailFlowChange getter " + '"Get-Purview$resource"'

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

    foreach ($route in 'GetMipSavedQueries',
        'GetPurviewClassificationType', 'GetDlpSetting', 'GetCopilotDataShareSettings',
        'GetAuditEnabled', 'GetPurviewDeviceOnboardingPackage', 'GetPurviewDeviceOffboardingPackage',
        'GetPurviewCatalogOverview') {
        $kind = if ($route -in 'GetMipSavedQueries', 'GetPurviewCatalogOverview') { 'comparison' } else { 'case' }
        $surface = if ($route -eq 'GetPurviewCatalogOverview') { 'Service' } else { 'Proxy' }
        "$portal Invoke-PurviewRegisteredRoute $surface $kind $route"
    }
    foreach ($route in 'GetCachedRoles', 'GetSpaAuthCode', 'GetToken', 'GetToken catch') {
        "$portal Set-PurviewConnectionSettingsCore profile $route"
    }
}

function Get-OwnershipExpression {
    param($Node)
    while ($Node -is [ParenExpressionAst] -or $Node -is [ConvertExpressionAst]) {
        if ($Node -is [ConvertExpressionAst]) {
            if ($Node.Type.TypeName.FullName -notin 'string', 'System.String') { break }
            $Node = $Node.Child
            continue
        }
        $inner = $Node.Pipeline.GetPureExpression()
        if (!$inner) { break }
        $Node = $inner
    }
    return $Node
}

function Test-ReadbackTarget {
    param($Expression, $Source, $Owners, $Remaining)
    $value = Get-OwnershipExpression $Expression
    if ($value -is [ExpandableStringExpressionAst] -and
        !$Remaining.Remove(("$Source getter $($value.Extent.Text)").ToLowerInvariant())) {
        "$Source uses unreviewed interpolated ReadbackGetter"
    }
    if ($value -is [StringConstantExpressionAst] -and $Owners[$value.Value] -notlike 'functions/*') {
        "$Source names missing public ReadbackGetter $($value.Value)"
    }
}

function Get-DispatchSurface {
    param([Ast]$Node)
    for ($block = $Node.Parent; $block; $block = $block.Parent) {
        if ($block.Parent -is [SwitchStatementAst] -and
            $block.Parent.Condition.Extent.Text -eq '[string]$route.surface') {
            foreach ($clause in $block.Parent.Clauses) {
                if ($block -eq $clause.Item2) { return $clause.Item1.Value }
            }
        }
    }
    return 'unscoped'
}

function Get-TransportDecision {
    param([FunctionDefinitionAst]$Definition, [string[]]$RouteNames)
    $body = $Definition
    $selectors = '$Name', '$Service', '$route.name', '$routeName'
    foreach ($branch in $body.FindAll({ $args[0] -is [SwitchStatementAst] }, $true)) {
        $selector = $branch.Condition.Extent.Text
        if ($selector -notmatch '\$(Name|Service|route|routeName)\b') { continue }
        if ($Definition.Name -ne 'Invoke-PurviewRegisteredRoute' -or $branch.Flags -ne 'None') {
            'transport switch'
            continue
        }
        if ($selector -eq '[string]$route.surface') {
            foreach ($clause in $branch.Clauses) {
                if ($clause.Item1 -isnot [StringConstantExpressionAst] -or
                    $clause.Item1.Value -notin 'Portal', 'Proxy', 'Service') { 'transport switch' }
            }
            continue
        }
        $surface = Get-DispatchSurface $branch
        if ($selector -ne '$Name') { 'transport switch'; continue }
        foreach ($clause in $branch.Clauses) {
            $key = $clause.Item1
            if ($key -is [StringConstantExpressionAst]) { "$surface case $($key.Value)"; continue }
            # The two grouped cases use exactly one membership expression.
            if ($key -is [ScriptBlockExpressionAst] -and $key.ScriptBlock.EndBlock.Statements.Count -eq 1) {
                $statement = $key.ScriptBlock.EndBlock.Statements[0]
                if ($statement -is [PipelineAst]) {
                    $test = $statement.GetPureExpression()
                    if ($test -is [BinaryExpressionAst] -and $test.Operator -eq 'Iin' -and
                        $test.Left.Extent.Text -eq '$_' -and $test.Right -is [ArrayLiteralAst]) {
                        foreach ($item in $test.Right.Elements) {
                            if ($item -is [StringConstantExpressionAst]) { "$surface case $($item.Value)" }
                            else { 'transport switch' }
                        }
                        continue
                    }
                }
            }
            'transport switch'
        }
    }
    foreach ($method in $body.FindAll({ $args[0] -is [InvokeMemberExpressionAst] }, $true)) {
        if ((Get-OwnershipExpression $method.Expression).Extent.Text -in $selectors) { 'selector method' }
    }
    foreach ($test in $body.FindAll({ $args[0] -is [BinaryExpressionAst] }, $true)) {
        # Boolean composition does not select a route. Nested comparisons are scanned separately.
        if ($test.Operator -in 'And', 'Or', 'Xor') { continue }
        # A cookie-name check supplies the XsrfHeader switch, not a route.
        if ($Definition.Name -eq 'Set-PurviewConnectionSettingsCore' -and
            $test.Parent -is [CommandExpressionAst] -and $test.Parent.Parent.Parent.Parent -is [CommandParameterAst] -and
            $test.Parent.Parent.Parent.Parent.ParameterName -eq 'XsrfHeader') { continue }
        $left = Get-OwnershipExpression $test.Left
        $right = Get-OwnershipExpression $test.Right
        if ($right.Extent.Text -in $selectors) { $left, $right = $right, $left }
        if ($left.Extent.Text -notin $selectors) { continue }
        if ($left.Extent.Text -eq '$Name' -and $test.Operator -in 'Ieq', 'Ceq' -and
            $right -is [StringConstantExpressionAst]) {
            "$(Get-DispatchSurface $test) comparison $($right.Value)"
        } else { 'unreviewed comparison' }
    }
    foreach ($table in $body.FindAll({ $args[0] -is [HashtableAst] }, $true)) {
        # Authentication validation rows carry a path and status. Other named
        # objects matter here only if they identify an actual registry route.
        $keys = foreach ($entry in $table.KeyValuePairs) {
            if ($entry.Item1 -is [StringConstantExpressionAst]) { $entry.Item1.Value }
        }
        $isValidationProfile = $keys -contains 'Path' -and $keys -contains 'StatusCode'
        foreach ($pair in $table.KeyValuePairs) {
            if ($pair.Item1 -is [StringConstantExpressionAst] -and $pair.Item1.Value -eq 'Name' -and
                $pair.Item2 -is [PipelineAst]) {
                $value = Get-OwnershipExpression $pair.Item2.GetPureExpression()
                if ($value -is [StringConstantExpressionAst]) {
                    if (!$isValidationProfile -and $value.Value -notin $RouteNames) { continue }
                    $context = ''
                    for ($scope = $table.Parent; $scope; $scope = $scope.Parent) {
                        if ($scope -is [CatchClauseAst]) { $context = ' catch'; break }
                    }
                    "profile $($value.Value)$context"
                }
            }
        }
    }
}

function Test-PurviewLocalCall {
    param([CommandAst]$Call, [string]$Name)
    # Only credit unconditional declarations. Process may run zero times.
    for ($scope = $Call.Parent; $scope; $scope = $scope.Parent) {
        if ($scope -is [ScriptBlockAst] -and $scope.Parent -is [FunctionDefinitionAst]) {
            foreach ($block in $scope.BeginBlock, $scope.ProcessBlock, $scope.EndBlock) {
                if (!$block -or ($block -ne $scope.BeginBlock -and
                    ($Call.Extent.StartOffset -lt $block.Extent.StartOffset -or
                     $Call.Extent.EndOffset -gt $block.Extent.EndOffset))) { continue }
                foreach ($statement in $block.Statements) {
                    if ($statement -is [FunctionDefinitionAst] -and $statement.Name -eq $Name -and
                        $statement.Extent.StartOffset -lt $Call.Extent.StartOffset) { return $true }
                }
            }
        }
    }
    return $false
}

function Find-PurviewOwnershipViolation {
    param([hashtable]$Scripts, [string[]]$Exceptions = @(), [string[]]$RouteNames = @())

    $owners = @{}
    $aliases = @{}
    # Consume once per occurrence. Tenant discovery uses two REST lookups.
    $remaining = [Collections.Generic.List[string]]::new()
    foreach ($exception in $Exceptions) { $remaining.Add($exception.ToLowerInvariant()) }

    foreach ($path in $Scripts.Keys) {
        $ast = $Scripts[$path]
        if (($ast.EndBlock -and !$ast.EndBlock.Unnamed) -or $ast.ScriptRequirements -or $ast.UsingStatements.Count -or
            $ast.BeginBlock -or $ast.ProcessBlock -or $ast.ParamBlock -or
            $ast.DynamicParamBlock -or $ast.CleanBlock -or $ast.EndBlock.Traps) {
            "$path has file-level declarations incompatible with consolidation"
        }
        foreach ($scoped in $ast.FindAll({ $args[0] -is [FunctionDefinitionAst] -and $args[0].Name.Contains(':') }, $true)) {
            "$path uses scoped function name $($scoped.Name)"
        }
        foreach ($definition in $ast.EndBlock.Statements) {
            if ($definition -isnot [FunctionDefinitionAst]) {
                if ($definition -is [AssignmentStatementAst] -and $definition.Operator -eq 'Equals' -and
                    $remaining.Remove(("$path init $($definition.Left.Extent.Text)").ToLowerInvariant())) {
                    foreach ($command in $definition.Right.FindAll({ $args[0] -is [CommandAst] -or
                        $args[0] -is [FunctionDefinitionAst] }, $true)) {
                        if ($path -eq 'internal/functions/Get-PurviewPageHeader.ps1' -and
                            $command -is [CommandAst] -and $command.Parent -eq $definition.Right -and
                            $command.CommandElements[0] -is [ScriptBlockExpressionAst]) { continue }
                        "$path has unexpected import-time command at line $($command.Extent.StartLineNumber)"
                    }
                    continue
                }
                "$path at line $($definition.Extent.StartLineNumber) has unexpected import-time code"
                continue
            }
            $name = $definition.Name
            if ($owners.ContainsKey($name)) { "$path duplicates $name from $($owners[$name])" }
            $owners[$name] = $path
            if (!$definition.Body.ParamBlock) { continue }
            foreach ($attribute in $definition.Body.ParamBlock.Attributes) {
                if ($attribute.TypeName.GetReflectionAttributeType() -eq [System.Management.Automation.AliasAttribute]) {
                    foreach ($argument in $attribute.PositionalArguments) {
                        if ($argument -isnot [StringConstantExpressionAst]) { "$path has unsupported alias"; continue }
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

    $domains = 'internal/functions/PolicyReport.ps1', 'internal/functions/RetentionLocation.ps1', 'internal/functions/AuditSearch.ps1'
    $projectionCalls = 'Resolve-PurviewPolicyCollection', 'Get-PurviewComplianceAssignedGuid',
        'Test-PurviewRecordIdentity'

    foreach ($path in $Scripts.Keys) {
        $internal = $path -like 'internal/functions/*'
        foreach ($definition in $Scripts[$path].EndBlock.Statements) {
            if ($definition -isnot [FunctionDefinitionAst]) { continue }
            $caller = $definition.Name
            $source = "$path $caller"
            foreach ($call in $definition.FindAll({ $args[0] -is [CommandAst] }, $true)) {
                for ($i = 1; $i -lt $call.CommandElements.Count; $i++) {
                    $arg = $call.CommandElements[$i]
                    if ($arg -is [CommandParameterAst] -and $arg.ParameterName -eq 'ReadbackGetter') {
                        $getter = $arg.Argument ?? $call.CommandElements[$i + 1]
                        Test-ReadbackTarget $getter $source $owners $remaining
                    }
                }
                $name = $call.GetCommandName()
                $location = "$source at line $($call.Extent.StartLineNumber)"
                if (!$name) {
                    if ($call.InvocationOperator -eq 'Dot') { "$location uses dynamic dot sourcing" }
                    if ($path -eq $domains[0]) { "$location uses computed dispatch in a projection" }
                    continue
                }
                $target = ($name -split '\\')[-1]
                if ($target -match '^(script|global|local|private):') { $target = $target.Split(':')[-1] }
                if ($aliases.ContainsKey($target)) { $target = $aliases[$target] }
                if ($target -in 'Invoke-WebRequest', 'Invoke-RestMethod', 'iwr', 'irm', 'curl', 'curl.exe',
                    'wget', 'wget.exe', 'Start-BitsTransfer') {
                    if (!$internal -or !$remaining.Remove(("$source $target").ToLowerInvariant())) { "$location directly calls HTTP via $target" }
                    continue
                }
                if ($target -in 'Invoke-Expression', 'iex') { "$location invokes a computed expression" }
                if ($target -in 'Set-Alias', 'New-Alias', 'sal', 'nal') { "$location creates a runtime alias" }
                if ($name -eq $target -and (Test-PurviewLocalCall -Call $call -Name $target)) { continue }
                $owner = $owners[$target]
                if (!$owner) {
                    if ($target -match '^[a-z]+-Purview') { "$location calls missing command $target" }
                    elseif ($path -eq $domains[0] -and $target -notin 'Sort-Object', 'Where-Object',
                        'ForEach-Object', 'Select-Object', 'Write-Output') {
                        "$location calls unexpected projection dependency $target"
                    }
                }
                elseif ($internal -and $owner -like 'functions/*') {
                    if (!$remaining.Remove(("$source $target").ToLowerInvariant())) { "$location calls public command $target" }
                }
                elseif ($internal -and $owner -in $domains -and $owner -ne $path) {
                    "$location calls $target in $owner"
                }
                elseif ($path -eq $domains[0] -and ($target -like 'Invoke-Purview*' -or
                    ($owner -ne $path -and $target -notin $projectionCalls))) {
                    "$location calls unexpected projection dependency $target"
                }
            }

            # Literal getter names in change splats refer to PowerShell commands.
            # Remote ReadbackCmdlet strings and calculated getters have separate contracts.
            foreach ($table in $definition.FindAll({ $args[0] -is [HashtableAst] }, $true)) {
                foreach ($pair in $table.KeyValuePairs) {
                    if ($pair.Item1 -isnot [StringConstantExpressionAst] -or $pair.Item1.Value -ne 'ReadbackGetter') { continue }
                    if ($pair.Item2 -isnot [PipelineAst]) { continue }
                    Test-ReadbackTarget $pair.Item2.GetPureExpression() $source $owners $remaining
                }
            }

            if ($path -notmatch '^internal/functions/(PortalTransport|Invoke-Purview(Portal|Proxy|Page|Service|SessionWeb)Request)\.ps1$') { continue }
            foreach ($decision in Get-TransportDecision $definition $RouteNames) {
                if ($decision -in 'transport switch', 'selector method', 'unreviewed comparison' -or
                    !$remaining.Remove(("$source $decision").ToLowerInvariant())) {
                    "$source selects feature route via $decision"
                }
            }
        }
    }
    foreach ($unused in $remaining) { "Unused ownership exception $unused" }
}
