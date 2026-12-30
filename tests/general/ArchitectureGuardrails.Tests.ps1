using namespace System.Management.Automation
using namespace System.Management.Automation.Language

BeforeAll {
    . "$PSScriptRoot/../assets/ArchitectureOwnership.ps1"

    function Find-PurviewResponseCast {
        param([Ast]$ScriptAst)

        # Parameter types are declarations. Only inspect explicit casts and -as expressions.
        $casts = $ScriptAst.FindAll({
            param($node)
            $node -is [ConvertExpressionAst] -or
                ($node -is [BinaryExpressionAst] -and $node.Operator -eq [TokenKind]::As)
        }, $true)
        foreach ($cast in $casts) {
            if ($cast -is [ConvertExpressionAst]) {
                $target = $cast.StaticType
                $operand = $cast.Child
            }
            else {
                $typeExpression = $cast.Right
                # GetPureExpression unwraps a single command expression without executing a pipeline.
                while ($typeExpression -is [ParenExpressionAst]) {
                    $typeExpression = $typeExpression.Pipeline.GetPureExpression()
                }
                if ($typeExpression -is [TypeExpressionAst]) {
                    $target = $typeExpression.TypeName.GetReflectionType()
                }
                elseif ($typeExpression -is [StringConstantExpressionAst]) {
                    $target = [PSTypeName]::new($typeExpression.Value).Type
                }
                else { continue }
                $operand = $cast.Left
            }
            if ($null -eq $target -or ([Nullable]::GetUnderlyingType($target) ?? $target) -notin [bool], [int], [datetime]) {
                continue
            }

            # MemberExpressionAst includes method calls. Find also descends into interpolated subexpressions.
            $field = $operand.Find({
                param($node)
                $node -is [IndexExpressionAst] -or ($node -is [MemberExpressionAst] -and -not $node.Static)
            }, $true)
            if ($field) { $cast }
        }
    }
}

Describe 'PurviewInternals architecture guardrails' {
    BeforeAll {
        $moduleRoot = Join-Path $PSScriptRoot '../../PurviewInternals'
        $moduleFiles = @(Get-ChildItem -LiteralPath $moduleRoot -File -Recurse -Force -ErrorAction Stop |
            Sort-Object FullName -CaseSensitive)
        $moduleScripts = foreach ($file in $moduleFiles | Where-Object Extension -in '.ps1', '.psm1', '.psd1') {
            $parseErrors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$parseErrors)
            @{
                File = $file
                Ast = $ast
                ParseErrors = $parseErrors
            }
        }
        $publicRoot = (Get-Item -LiteralPath (Join-Path $moduleRoot 'functions')).FullName
        $publicPrefix = $publicRoot + [IO.Path]::DirectorySeparatorChar
        $publicScripts = @($moduleScripts | Where-Object {
            $_.File.Extension -eq '.ps1' -and $_.File.FullName.StartsWith($publicPrefix, [StringComparison]::Ordinal)
        })
        if ($publicScripts.Count -eq 0) {
            throw 'No public Purview cmdlet scripts were found.'
        }
    }

    It 'parses every module script and data file without errors' {
        $violations = foreach ($scriptFile in $moduleScripts) {
            foreach ($parseError in $scriptFile.ParseErrors) {
                '{0}:{1}: {2}' -f $parseError.Extent.File, $parseError.Extent.StartLineNumber, $parseError.Message
            }
        }
        $violations | Should -BeNullOrEmpty
    }

    It 'lists exactly the public function filenames in FunctionsToExport' {
        $publicFunctions = @($publicScripts.File.BaseName)
        $manifest = Import-PowerShellDataFile -LiteralPath (Join-Path $moduleRoot 'PurviewInternals.psd1') -ErrorAction Stop
        $exports = @($manifest.FunctionsToExport)

        $differences = Compare-Object -ReferenceObject $publicFunctions -DifferenceObject $exports -CaseSensitive |
            ForEach-Object {
                if ($_.SideIndicator -eq '<=') {
                    "Missing export: $($_.InputObject)"
                }
                else {
                    "Extra export: $($_.InputObject)"
                }
            }
        $differences | Should -BeNullOrEmpty
    }

    It 'defines exactly one top-level function per public file with a matching name' {
        $violations = foreach ($scriptFile in $publicScripts) {
            $definitions = @($scriptFile.Ast.FindAll({ $args[0] -is [FunctionDefinitionAst] }, $false))
            if ($definitions.Count -ne 1 -or $definitions[0].Name -cne $scriptFile.File.BaseName) {
                '{0}: expected exactly one top-level function named {1}; found {2}' -f $scriptFile.File.FullName, $scriptFile.File.BaseName, ($definitions.Name -join ', ')
            }
        }
        $violations | Should -BeNullOrEmpty
    }

    It 'has no HttpUtility references in module files' {
        $violations = @(
            foreach ($scriptFile in $moduleScripts) {
                $scriptFile.Ast.FindAll({
                    param($node)
                    ($node -is [System.Management.Automation.Language.TypeExpressionAst] -or
                        $node -is [System.Management.Automation.Language.TypeConstraintAst]) -and
                        $node.TypeName.FullName -match '(?i)^(System\.)?Web\.HttpUtility$'
                }, $true) | ForEach-Object { '{0}:{1}: {2}' -f $_.Extent.File, $_.Extent.StartLineNumber, $_.Extent.Text }
            }
            $moduleFiles | Select-String -Pattern '(?i)\b(?:System\.)?Web\.HttpUtility\b' -ErrorAction Stop |
                ForEach-Object { '{0}:{1}: {2}' -f $_.Path, $_.LineNumber, $_.Line.Trim() }
        )
        $violations | Should -BeNullOrEmpty
    }

    It 'uses approved verbs in public, internal, and nested functions' {
        $approvedVerbs = (Get-Verb).Verb
        $violations = foreach ($scriptFile in $moduleScripts) {
            foreach ($definition in $scriptFile.Ast.FindAll({ $args[0] -is [FunctionDefinitionAst] }, $true)) {
                $name = ($definition.Name -split ':')[-1]
                $verb = ($name -split '-', 2)[0]
                if ($name -notlike '*-*' -or $verb -notin $approvedVerbs) {
                    '{0}:{1}: {2}' -f $definition.Extent.File, $definition.Extent.StartLineNumber, $definition.Name
                }
            }
        }
        $violations | Should -BeNullOrEmpty
    }

    It 'declares singular output types on public cmdlets except for documented raw arrays and excludes hashtable types' {
        $rawArrayCmdlets = @(
            'Get-PurviewAIHubActionStatus'
            'Get-PurviewBillingAccount'
            'Get-PurviewBillingConfiguration'
        )
        $violations = foreach ($scriptFile in $publicScripts) {
            foreach ($definition in $scriptFile.Ast.FindAll({ $args[0] -is [FunctionDefinitionAst] }, $false)) {
                $attributes = @($definition.Body.ParamBlock.Attributes | Where-Object {
                    $_.TypeName.GetReflectionAttributeType() -eq [OutputType]
                })
                if ($attributes.Count -eq 0) {
                    '{0}:{1}: Missing OutputType on {2}' -f $definition.Extent.File, $definition.Extent.StartLineNumber, $definition.Name
                }
                foreach ($attribute in $attributes) {
                    if ($attribute.PositionalArguments.Count -eq 0) {
                        '{0}:{1}: Empty OutputType on {2}' -f $definition.Extent.File, $attribute.Extent.StartLineNumber, $definition.Name
                    }
                    foreach ($argument in $attribute.PositionalArguments) {
                        $typeName = switch ($argument) {
                            { $_ -is [TypeExpressionAst] } { $_.TypeName.FullName }
                            { $_ -is [StringConstantExpressionAst] } { $_.Value }
                        }
                        $type = ([PSTypeName]$typeName).Type ?? ([PSTypeName]"System.Management.Automation.$typeName").Type
                        if ($type -eq [object[]] -and $definition.Name -in $rawArrayCmdlets) {
                            continue
                        }
                        if ($type.IsArray -or $type -eq [array] -or $typeName -match '\[[,]*\]$' -or
                            $type -in [hashtable], [OrderedHashtable] -or
                            $typeName -match '(?:^|\.)(?:Ordered)?Hashtable$') {
                            '{0}:{1}: {2}' -f $definition.Extent.File, $attribute.Extent.StartLineNumber, $attribute.Extent.Text
                        }
                    }
                }
            }
        }
        $violations | Should -BeNullOrEmpty
    }

    It 'does not use Write-Output with direct or statically splatted NoEnumerate in public cmdlets' {
        # Get-PurviewClassificationType uses a unary comma to preserve the tested
        # empty and singleton arrays returned by the classifications route.
        $violations = foreach ($scriptFile in $publicScripts) {
            $commands = $scriptFile.Ast.FindAll({
                $args[0] -is [CommandAst] -and
                    $args[0].GetCommandName() -in 'Write-Output', 'Microsoft.PowerShell.Utility\Write-Output', 'echo', 'write'
            }, $true)
            foreach ($command in $commands) {
                $direct = $command.CommandElements | Where-Object {
                    $_ -is [CommandParameterAst] -and 'NoEnumerate'.StartsWith($_.ParameterName, [StringComparison]::OrdinalIgnoreCase)
                }
                $splats = $command.CommandElements | Where-Object { $_ -is [VariableExpressionAst] -and $_.Splatted }
                $staticSplat = foreach ($splat in $splats) {
                    # Resolve literal hashtables assigned in the same lexical script block.
                    $scope = $command
                    while ($scope -isnot [ScriptBlockAst]) { $scope = $scope.Parent }
                    $assignments = $scope.FindAll({
                        $args[0] -is [AssignmentStatementAst] -and $args[0].Left -is [VariableExpressionAst]
                    }, $false)
                    foreach ($assignment in $assignments) {
                        if ($assignment.Extent.EndOffset -gt $command.Extent.StartOffset -or
                            $assignment.Left.VariablePath.UserPath -ne $splat.VariablePath.UserPath -or
                            $assignment.Right -isnot [CommandExpressionAst]) { continue }
                        $table = $assignment.Right.Expression
                        while ($table -is [ConvertExpressionAst]) { $table = $table.Child }
                        if ($table -isnot [HashtableAst]) { continue }
                        foreach ($pair in $table.KeyValuePairs) {
                            if ($pair.Item1 -is [StringConstantExpressionAst] -and $pair.Item1.Value.Length -gt 0 -and
                                'NoEnumerate'.StartsWith($pair.Item1.Value, [StringComparison]::OrdinalIgnoreCase) -and
                                $pair.Item2.Extent.Text -eq '$true') { $pair.Item1 }
                        }
                    }
                }
                if ($direct -or $staticSplat) {
                    '{0}:{1}: {2}' -f $command.Extent.File, $command.Extent.StartLineNumber, $command.Extent.Text
                }
            }
        }
        $violations | Should -BeNullOrEmpty
    }

    It 'does not reference function definitions through the Function drive' {
        $violations = foreach ($scriptFile in $moduleScripts) {
            $scriptFile.Ast.FindAll({
                param($node)
                $node -is [VariableExpressionAst] -and $node.VariablePath.DriveName -eq 'function'
            }, $true) | ForEach-Object { '{0}:{1}: {2}' -f $_.Extent.File, $_.Extent.StartLineNumber, $_.Extent.Text }
        }
        $violations | Should -BeNullOrEmpty
    }

    It 'checks ownership, import behavior and direct dependencies across both function trees' {
        $scripts = @{}
        foreach ($scriptFile in $moduleScripts) {
            $path = [IO.Path]::GetRelativePath($moduleRoot, $scriptFile.File.FullName).Replace('\', '/')
            if ($path -match '^(internal/)?functions/.+\.ps1$') { $scripts[$path] = $scriptFile.Ast }
        }
        $scripts.Count | Should -BeGreaterThan 0
        $registry = Get-Content -LiteralPath "$PSScriptRoot/../../build/metadata/purview-surface-registry.json" -Raw |
            ConvertFrom-Json -Depth 80
        $registry.routes.name | Should -Contain 'GetDlpSetting'
        Find-PurviewOwnershipViolation -Scripts $scripts -RouteNames $registry.routes.name -Exceptions (Get-PurviewOwnershipException) |
            Should -BeNullOrEmpty

        foreach ($anchor in @{
            'PolicyReport.ps1' = 'Get-PurviewPolicyReport'
            'RetentionLocation.ps1' = 'Get-PurviewRetentionLocationAssessment'
            'AuditSearch.ps1' = @('Find-PurviewAuditSearchJob', 'ConvertFrom-PurviewAuditEventPage')
            'DomainRecords.ps1' = 'Resolve-PurviewPolicyCollection'
            'PortalTransport.ps1' = 'Invoke-PurviewRegisteredRoute'
            'Invoke-PurviewAdminApiCommand.ps1' = 'Invoke-PurviewAdminApiCommand'
        }.GetEnumerator()) {
            $file = $scripts["internal/functions/$($anchor.Key)"]
            $definitions = $file.EndBlock.Statements.Where({ $_ -is [FunctionDefinitionAst] }).Name
            foreach ($expected in $anchor.Value) {
                $definitions | Should -Contain $expected
            }
        }
    }

    It 'passes PSScriptAnalyzer without errors or warnings' -Skip:($env:CI -ne 'true' -and -not (Get-Module -ListAvailable -Name PSScriptAnalyzer)) {
        Get-Module -Name PSScriptAnalyzer -All | Where-Object Version -ne '1.25.0' | Remove-Module -Force -ErrorAction Stop
        Import-Module -Name PSScriptAnalyzer -RequiredVersion '1.25.0' -Force -ErrorAction Stop
        $violations = foreach ($file in $moduleFiles | Where-Object Extension -in '.ps1', '.psm1') {
            Invoke-ScriptAnalyzer -Path $file.FullName -Severity Error,Warning -ErrorAction Stop |
                ForEach-Object { '{0}:{1}: {2} {3}: {4}' -f $_.ScriptPath, $_.Line, $_.Severity, $_.RuleName, $_.Message }
        }
        $violations | Should -BeNullOrEmpty
    }

    It 'uses safe conversions for response properties in public cmdlets' {
        # These members come from local request metadata and Group-Object respectively.
        $localCasts = @{
            'Search-PurviewCatalog' = '[bool]$route.body.enableRankingFunction'
            'Get-PurviewAuditEventAggregate' = '[int]$_.Count'
        }
        $violations = foreach ($scriptFile in $publicScripts) {
            foreach ($cast in Find-PurviewResponseCast -ScriptAst $scriptFile.Ast) {
                if ($cast.Extent.Text -eq $localCasts[$scriptFile.File.BaseName]) { continue }
                '{0}:{1}: {2}' -f $cast.Extent.File, $cast.Extent.StartLineNumber, $cast.Extent.Text
            }
        }
        $violations | Should -BeNullOrEmpty
    }
}

Describe 'Guardrail 12 response cast detection' {
    It 'detects <_>' -ForEach @(
        '[bool]$response.enabled'
        '[int](($response.count))'
        '[datetime]$record.created'
        '$response.enabled -as [bool]'
        '$response.count -as [int]'
        '$record.created -as [datetime]'
        '$response.enabled -as ([bool])'
        '$response.enabled -as ''bool'''
        '$response.enabled -as ''System.Boolean'''
        '$response.count -as ''int'''
        '$response.count -as ''Int32'''
        '$record.created -as ''datetime'''
        '$record.created -as ''System.DateTime'''
        '$response.enabled -as ''Nullable[bool]'''
        '$response.count -as (("System.Nullable[System.Int32]"))'
        '[Nullable[bool]]$response.enabled'
        '[Nullable[int]]$response.count'
        '[Nullable[datetime]]$record.created'
        '$response["count"] -as [System.Nullable[System.Int32]]'
        '[bool]$response.Item(''enabled'')'
        '[bool]("$($response.ok)")'
    ) {
        $errors = $null
        $ast = [Parser]::ParseInput($_, [ref]$null, [ref]$errors)
        $errors | Should -BeNullOrEmpty
        $casts = @(Find-PurviewResponseCast -ScriptAst $ast)
        $casts | Should -HaveCount 1
        $casts[0].Extent.Text | Should -BeExactly $_
    }

    It 'allows parameter types, local scalars and unrelated target types' {
        $source = @'
param([bool]$Enabled, [Nullable[int]]$PageSize, [datetime]$Start)
[int]$httpStatus
[bool]$Name
$PageSize -as [int]
[string]$response.name
$response.id -as [guid]
$response.id -as ('guid')
$response.name -as $targetType
[datetime]([datetime]::UtcNow)
'@
        $errors = $null
        $ast = [Parser]::ParseInput($source, [ref]$null, [ref]$errors)
        $errors | Should -BeNullOrEmpty
        Find-PurviewResponseCast -ScriptAst $ast | Should -BeNullOrEmpty
    }
}

Describe 'PowerShell ownership examples' {
    BeforeAll {
        function Get-ExampleAst([string]$Source) {
            $errors = $null
            $ast = [Parser]::ParseInput($Source, [ref]$null, [ref]$errors)
            if ($errors) { throw $errors[0] }
            $ast
        }
    }

    BeforeEach {
        $feature = 'internal/functions/Example.ps1'
        $report = 'internal/functions/PolicyReport.ps1'
        $transport = 'internal/functions/PortalTransport.ps1'
        $public = 'functions/Get-PurviewExample.ps1'
        $scripts = @{
            $feature = Get-ExampleAst 'function Get-PurviewValue($InputValue) { $InputValue }'
            $report = Get-ExampleAst 'function Get-PurviewPolicyReport { param($Row) $Row.Name }'
            $public = Get-ExampleAst 'function Get-PurviewExample { Get-PurviewValue 1; Get-PurviewPolicyReport }'
        }
        $scripts[$transport] = Get-ExampleAst 'function Invoke-PurviewRegisteredRoute {}'
    }

    It 'handles absent parameter blocks and dynamic keys under strict mode' {
        $scripts[$feature] = Get-ExampleAst 'function Get-PurviewValue { @{ $key = "v"; ReadbackGetter = ([string]"Get-PurviewExample") } }'
        $scripts[$transport] = Get-ExampleAst 'function Invoke-PurviewRegisteredRoute { @{ $key = "v" }; if ((Get-Item .) -eq $value) {} }'
        $errors = & {
            Set-StrictMode -Version Latest
            Find-PurviewOwnershipViolation $scripts
        }
        $errors | Should -BeNullOrEmpty
    }

    It 'allows a new feature file, local shadowing, public composition and computed route data' {
        $scripts[$feature] = Get-ExampleAst @'
function Get-PurviewValue {
    function Get-PurviewPolicyReport { param($Value) $Value }
    Get-PurviewPolicyReport 1
    Invoke-PurviewRegisteredRoute -Name $route
}
'@
        $scripts[$transport] = Get-ExampleAst 'function Invoke-PurviewRegisteredRoute { param($Name) $Name }'
        $scripts['functions/Set-PurviewExample.ps1'] = Get-ExampleAst @'
function Set-PurviewExample {
    Get-PurviewExample
    $options = @{ ReadbackGetter = 'Get-PurviewExample' }
    $other = @{ ReadbackCmdlet = 'Get-Remote'; ReadbackGetter = { Get-PurviewValue } }
}
'@
        Find-PurviewOwnershipViolation $scripts | Should -BeNullOrEmpty
    }

    It 'rejects <Case>' -ForEach @(
        @{ Case = 'an inline default'; Source = 'function Get-PurviewValue($n = (Get-PurviewExample)) {}'; Reason = 'calls public command' }
        @{ Case = 'a nested HTTP request'; Source = 'function Get-PurviewValue { Invoke-Command { Invoke-RestMethod $uri } }'; Reason = 'directly calls HTTP' }
        @{ Case = 'a native download'; Source = 'function Get-PurviewValue { curl.exe $uri }'; Reason = 'directly calls HTTP' }
        @{ Case = 'dynamic dot sourcing'; Source = 'function Get-PurviewValue { . $target }'; Reason = 'dynamic dot sourcing' }
        @{ Case = 'expression execution'; Source = 'function Get-PurviewValue { Get-Command X | Invoke-Expression }'; Reason = 'computed expression' }
        @{ Case = 'a nested script definition'; Source = 'function Get-PurviewValue { function script:Get-PurviewHidden {} }'; Reason = 'scoped function name' }
        @{ Case = 'a nested global definition'; Source = 'function Get-PurviewValue { function global:Get-PurviewHidden {} }'; Reason = 'scoped function name' }
        @{ Case = 'an explicit file end block'; Source = 'end { function Get-PurviewValue {} }'; Reason = 'file-level' }
        @{ Case = 'a cast getter'; Source = 'function Get-PurviewValue { @{ReadbackGetter=[string]"Get-PurviewGone"} }'; Reason = 'missing public ReadbackGetter' }
        @{ Case = 'a cast direct getter'; Source = 'function Get-PurviewValue { Invoke-Change -ReadbackGetter ([string]"Get-PurviewGone") }'; Reason = 'missing public ReadbackGetter' }
        @{ Case = 'a scoped definition'; Source = 'function script:Get-PurviewValue {}'; Reason = 'scoped function name' }
        @{ Case = 'a runtime alias'; Source = 'function Get-PurviewValue { Set-Alias net Invoke-WebRequest }'; Reason = 'runtime alias' }
        @{ Case = 'a script requirement'; Source = "#requires -Version 7.6`nfunction Get-PurviewValue {}"; Reason = 'file-level' }
        @{ Case = 'a missing direct getter'; Source = 'function Get-PurviewValue { Invoke-Change -ReadbackGetter ("Get-PurviewGone") }'; Reason = 'missing public ReadbackGetter' }
        @{ Case = 'a process-only binding'; Source = 'function Get-PurviewValue { process { function Get-PurviewExample {} } end { Get-PurviewExample } }'; Reason = 'calls public command' }
        @{ Case = 'a duplicate alias'; Source = 'function Get-PurviewValue { [Alias("X","x")]param() }'; Reason = 'duplicates alias' }
        @{ Case = 'a shadowing alias'; Source = 'function Get-PurviewValue { [Alias("Get-PurviewExample")]param() }'; Reason = 'shadows a module command' }
        @{ Case = 'a stale phone challenge check'; Source = 'function Get-PurviewValue { if (Test-PurviewPhoneSignInRemoteNgcChallengeSent $params) {} }'; Reason = 'missing command Test-PurviewPhoneSignInRemoteNgcChallengeSent' }
        @{ Case = 'a surviving caller'; Source = 'function Get-PurviewReplacement {}'; Reason = 'missing command Get-PurviewValue' }
        @{ Case = 'a conditional owner'; Source = 'if ($false) { function Get-PurviewValue {} }'; Reason = 'import-time' }
        @{ Case = 'a duplicate'; Source = 'function Get-PurviewPolicyReport {}'; Reason = 'duplicates Get-PurviewPolicyReport' }
        @{ Case = 'an internal HTTP alias'; Source = 'function Get-PurviewValue { iwr $uri }'; Reason = 'directly calls HTTP' }
        @{ Case = 'a public dependency'; Source = 'function Get-PurviewValue { Get-PurviewExample }'; Reason = 'calls public command' }
        @{ Case = 'a domain dependency'; Source = 'function Get-PurviewValue { Get-PurviewPolicyReport }'; Reason = 'in internal/functions/PolicyReport.ps1' }
        @{ Case = 'a shadow in the wrong scope'; Source = 'function Get-PurviewValue { function Get-PurviewPolicyReport {} }; function Get-PurviewOther { Get-PurviewPolicyReport }'; Reason = 'in internal/functions/PolicyReport.ps1' }
        @{ Case = 'a qualified call despite a shadow'; Source = 'function Get-PurviewValue { function Get-PurviewExample {}; PurviewInternals\Get-PurviewExample }'; Reason = 'calls public command' }
        @{ Case = 'a missing getter'; Source = 'function Get-PurviewValue { $args = @{ ReadbackGetter = "Get-PurviewGone" } }'; Reason = 'missing public ReadbackGetter' }
        @{ Case = 'a using directive'; Source = "using namespace System.IO`nfunction Get-PurviewValue {}"; Reason = 'file-level' }
    ) {
        $scripts[$feature] = Get-ExampleAst $Source
        (Find-PurviewOwnershipViolation $scripts) -join ' ' | Should -Match ([regex]::Escape($Reason))
    }

    It 'resolves function aliases without confusing them with parameter aliases' {
        $scripts[$public] = Get-ExampleAst "function Get-PurviewExample { [System.Management.Automation.Alias('ReadExample')]param([Alias('Id')]`$Name) }"
        $scripts[$feature] = Get-ExampleAst 'function Get-PurviewValue { ReadExample }'
        Find-PurviewOwnershipViolation $scripts | Should -Match 'calls public command Get-PurviewExample'
    }

    It 'allows pure local, recursive, same-file and shared validator calls' {
        $scripts[$report] = Get-ExampleAst @'
function Format-Row { param($Row) $Row }
function Get-PurviewPolicyReport {
    begin { function Test-PurviewLocal($n) { if ($n) { Test-PurviewLocal 0 } } }
    end {
        function Read-Row { Format-Row 1 }
        Test-PurviewLocal 1
        Test-PurviewRecordIdentity
        Read-Row | Where-Object { $_ } | Sort-Object Name | Select-Object Name | ForEach-Object { Write-Output $_ }
    }
}
'@
        $scripts[$feature] = Get-ExampleAst 'function Get-PurviewValue {}; function Test-PurviewRecordIdentity {}'
        Find-PurviewOwnershipViolation $scripts | Should -BeNullOrEmpty
        $scripts[$feature] = Get-ExampleAst 'function Get-PurviewValue { Format-Row }; function Test-PurviewRecordIdentity {}'
        Find-PurviewOwnershipViolation $scripts | Should -Match 'calls Format-Row in internal/functions/PolicyReport'
    }

    It 'keeps projections free of <Source>' -ForEach @(
        @{ Source = 'Invoke-PurviewRegisteredRoute -Name GetDlpSetting'; Reason = 'unexpected projection dependency' }
        @{ Source = '$Rows | ForEach-Object { Get-PurviewExample }'; Reason = 'calls public command' }
        @{ Source = 'Get-PurviewExample'; Reason = 'calls public command' }
        @{ Source = '$read = "Get-PurviewExample"; & $read'; Reason = 'computed dispatch' }
        @{ Source = 'Microsoft.PowerShell.Utility\Invoke-RestMethod $uri'; Reason = 'directly calls HTTP' }
    ) {
        $scripts[$report] = Get-ExampleAst "function Get-PurviewPolicyReport { $Source }"
        Find-PurviewOwnershipViolation $scripts | Should -Match $Reason
    }

    It 'accepts generic transport logic and pinned comparisons, grouped cases and profiles' {
        $scripts[$transport] = Get-ExampleAst @'
function Invoke-PurviewRegisteredRoute {
    $opts = @{ SetCookie = $true; $key = 'NewSession' }
    switch ($Method) { 'GET' {} }
    switch ($StatusCode) { 404 {} }
    if ((([string]'getExample') -ceq ([System.String]$Name)) -and $enabled) {}
    switch ($Name) { { $_ -in 'First','Second' } {} }
    if ($Name -and $Other) {}
    if ($Service -or $Enabled) {}
    [pscustomobject]@{ Name = 'Generic' }
    $profile = @{ Name = 'Example'; Path = '/sample'; StatusCode = 200 }
}
'@
        $pins = 'unscoped comparison GetExample', 'unscoped case First', 'unscoped case Second', 'profile Example' |
            ForEach-Object { "$transport Invoke-PurviewRegisteredRoute $_" }
        Find-PurviewOwnershipViolation $scripts $pins | Should -BeNullOrEmpty
    }

    It 'detects a case moved to another dispatch surface' {
        $code = 'function Invoke-PurviewRegisteredRoute { switch ([string]$route.surface) { "Proxy" { switch ($Name) { "First" {} } } } }'
        $pin = "$transport Invoke-PurviewRegisteredRoute Proxy case First"
        $scripts[$transport] = Get-ExampleAst $code
        Find-PurviewOwnershipViolation $scripts @($pin) | Should -BeNullOrEmpty
        $scripts[$transport] = Get-ExampleAst ($code.Replace('Proxy', 'Service'))
        $errors = @(Find-PurviewOwnershipViolation $scripts @($pin))
        $errors[0] | Should -Match 'Service case First'
        $errors[1] | Should -Match 'Unused ownership exception'
    }

    It 'distinguishes successful and failed validation profiles' {
        $code = 'function Test-Profile { try { @{Name="GetToken";Path="/token";StatusCode=200} } catch { @{Name="GetToken";Path="/token";StatusCode=200} } }'
        $pins = "$transport Test-Profile profile GetToken", "$transport Test-Profile profile GetToken catch"
        $scripts[$transport] = Get-ExampleAst $code
        Find-PurviewOwnershipViolation $scripts $pins | Should -BeNullOrEmpty
        $scripts[$transport] = Get-ExampleAst 'function Test-Profile { @{Name="GetToken";Path="/token";StatusCode=200}; @{Name="GetToken";Path="/token";StatusCode=200} }'
        $errors = @(Find-PurviewOwnershipViolation $scripts $pins)
        $errors[0] | Should -Match 'selects feature route'
        $errors[1] | Should -Match 'Unused ownership exception'
    }

    It 'pins the actual interpolated getter expression' {
        $scripts[$feature] = Get-ExampleAst 'function Get-PurviewValue { @{ ReadbackGetter = "Get-Purview$resource" } }'
        $pin = "$feature Get-PurviewValue getter " + '"Get-Purview$resource"'
        Find-PurviewOwnershipViolation $scripts @($pin) | Should -BeNullOrEmpty
        Find-PurviewOwnershipViolation $scripts | Should -Match 'unreviewed interpolated ReadbackGetter'
    }

    It 'binds a temporary route to its caller and rejects duplicate, moved and stale exceptions' {
        $exception = "$transport Invoke-PurviewRegisteredRoute unscoped comparison GetDlpSetting"
        $scripts[$transport] = Get-ExampleAst 'function Invoke-PurviewRegisteredRoute { if ($Name -eq "GetDlpSetting") { return 1 } }'
        Find-PurviewOwnershipViolation $scripts @($exception) | Should -BeNullOrEmpty
        $scripts[$transport] = Get-ExampleAst 'function Invoke-PurviewRegisteredRoute { if ($Name -eq "GetDlpSetting") {}; if ($Name -eq "GetDlpSetting") {} }'
        Find-PurviewOwnershipViolation $scripts @($exception) | Should -Match 'selects feature route'
        $scripts[$transport] = Get-ExampleAst 'function Invoke-PurviewRegisteredRoute { "GetDlpSetting" }'
        Find-PurviewOwnershipViolation $scripts @($exception) | Should -Match 'Unused ownership exception'
        $scripts[$transport] = Get-ExampleAst 'function Get-PurviewOther { if ($Name -eq "GetDlpSetting") {} }'
        $errors = @(Find-PurviewOwnershipViolation $scripts @($exception))
        $errors.Count | Should -Be 2
        $errors[0] | Should -Match 'selects feature route'
        $errors[1] | Should -Match 'Unused ownership exception'
    }

    It 'allows Admin read classification and passing the command name as data' {
        $scripts['internal/functions/Invoke-PurviewAdminApiCommand.ps1'] = Get-ExampleAst @'
function Invoke-PurviewAdminApiCommand {
    $isRead = $CmdletName -like 'Get-*'
    $request = @{ CmdletName = $CmdletName }
    switch ($StatusCode) { 429 {} }
}
'@
        Find-PurviewOwnershipViolation $scripts | Should -BeNullOrEmpty
    }

    It 'rejects Admin command selection via <_>' -ForEach @(
        'if ($CmdletName -eq "Set-PolicyConfig") {}'
        'if ($CmdletName -in "Get-ComplianceSearch", "Get-ComplianceCase") {}'
        '$rejected = $CmdletName -in "New-JitConfiguration", "Set-JitConfiguration"'
        'if ($CmdletName -like "Get-Compliance*") {}'
        'if ("Get-*" -like $CmdletName) {}'
        'if (([string]$CmdletName).Equals("Remove-JitConfiguration")) {}'
        'switch -Wildcard ($CmdletName) { "Get-Compliance*" {} }'
    ) {
        $scripts['internal/functions/Invoke-PurviewAdminApiCommand.ps1'] = Get-ExampleAst "function Invoke-PurviewAdminApiCommand { $_ }"
        Find-PurviewOwnershipViolation $scripts | Should -Match 'selects feature route'
    }

    It 'rejects feature selection inside transport via <_>' -ForEach @(
        'switch ($Name) { { $_.StartsWith("Get") } {} }'
        'switch ([string]$Name) { "GetNewFeature" {} }'
        '$routeName = $Name; switch ($routeName) { "GetNewFeature" {} }'
        'switch ($Name) { "GetAuditRecords" {} }'
        'switch ($Name) { "GetAuditLogSearch" {} }'
        'if ($Name -in "GetAuditRecords","GetNewFeature") {}'
        'if ($Name.Equals("GetNewFeature")) {}'
        'if ($Name -and [string]$Name -eq "ResetAudit") {}'
        'if (([string]$Name).Equals("ResetAudit")) {}'
        'if ($routeName -eq "ResetAudit") {}'
        'if ($Name -eq "getNewFeature") {}'
        'if ($Name -eq "ResetAudit") {}'
        'switch ($Name) { "getdlpsetting" {} }'
        'switch -Regex ($Name) { "^GetNewFeature$" {} }'
        'switch -Wildcard ($Name) { "GetDlp*" {} }'
        'switch ($Service) { "Dlp" { return 1 } }'
        '$request = @{ Name = "GetDlpSetting" }'
        'if ($Name -eq "GetNewFeature") { return 1 }'
    ) {
        $scripts[$transport] = Get-ExampleAst "function Invoke-PurviewRegisteredRoute { $_ }"
        Find-PurviewOwnershipViolation $scripts -RouteNames 'GetDlpSetting' | Should -Match 'transport switch|feature route'
    }

    It 'pins the public call to its actual file and caller and allows public composition' {
        $exception = "$feature Get-PurviewValue Get-PurviewExample"
        $scripts[$feature] = Get-ExampleAst 'function Get-PurviewValue { Get-PurviewExample }'
        $scripts[$public] = Get-ExampleAst 'function Get-PurviewExample {}'
        Find-PurviewOwnershipViolation $scripts @($exception) | Should -BeNullOrEmpty
        $scripts[$feature] = Get-ExampleAst 'function Get-PurviewOther { Get-PurviewExample }'
        $errors = @(Find-PurviewOwnershipViolation $scripts @($exception))
        $errors[0] | Should -Match 'calls public command'
        $errors[1] | Should -Match 'Unused ownership exception'
    }

    It 'limits import-time state to the named initializer' {
        $exception = "$feature init " + '$state'
        $scripts[$feature] = Get-ExampleAst '$state = @{}; function Get-PurviewValue {}'
        Find-PurviewOwnershipViolation $scripts @($exception) | Should -BeNullOrEmpty
        $scripts[$feature] = Get-ExampleAst '$state = @{}; $extra = 1; function Get-PurviewValue {}'
        Find-PurviewOwnershipViolation $scripts @($exception) | Should -Match 'import-time'
    }

    It 'rejects commands inside a permitted initializer' {
        $scripts[$feature] = Get-ExampleAst '$state = $(Invoke-WebRequest $uri); function Get-PurviewValue {}'
        Find-PurviewOwnershipViolation $scripts @("$feature init " + '$state') | Should -Match 'import-time command'
    }

    It 'rejects public HTTP even with an exception' {
        $scripts[$public] = Get-ExampleAst 'function Get-PurviewExample { Invoke-WebRequest $uri }'
        $errors = @(Find-PurviewOwnershipViolation $scripts @("$public Get-PurviewExample Invoke-WebRequest"))
        $errors[0] | Should -Match 'directly calls HTTP'
        $errors[1] | Should -Match 'Unused ownership exception'
    }

    It 'keeps the public HTTP boundary even for qualified aliases' {
        $scripts[$public] = Get-ExampleAst 'function Get-PurviewExample { Microsoft.PowerShell.Utility\irm $uri }'
        Find-PurviewOwnershipViolation $scripts | Should -Match 'directly calls HTTP'
    }
}
