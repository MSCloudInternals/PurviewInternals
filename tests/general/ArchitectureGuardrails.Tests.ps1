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
        Find-PurviewOwnershipViolation -Scripts $scripts -Exceptions (Get-PurviewOwnershipException) |
            Should -BeNullOrEmpty

        foreach ($anchor in @{
            'PolicyReport.ps1' = 'Get-PurviewPolicyReport'
            'RetentionLocation.ps1' = 'Get-PurviewRetentionLocationAssessment'
            'DomainRecords.ps1' = 'Resolve-PurviewPolicyCollection'
            'PortalTransport.ps1' = 'Invoke-PurviewRegisteredRoute'
        }.GetEnumerator()) {
            $file = $scripts["internal/functions/$($anchor.Key)"]
            $file.EndBlock.Statements.Where({ $_ -is [FunctionDefinitionAst] }).Name |
                Should -Contain $anchor.Value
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
        $scripts[$public] = Get-ExampleAst "function Get-PurviewExample { [Alias('ReadExample')]param([Alias('Id')]`$Name) }"
        $scripts[$feature] = Get-ExampleAst 'function Get-PurviewValue { ReadExample }'
        Find-PurviewOwnershipViolation $scripts | Should -Match 'calls public command Get-PurviewExample'
    }

    It 'keeps projections free of <_>' -ForEach @(
        'Invoke-PurviewRegisteredRoute -Name GetDlpSetting'
        'Get-PurviewExample'
        '$read = "Get-PurviewExample"; & $read'
        'Microsoft.PowerShell.Utility\Invoke-RestMethod $uri'
    ) {
        $scripts[$transport] = Get-ExampleAst 'function Invoke-PurviewRegisteredRoute {}'
        $scripts[$report] = Get-ExampleAst "function Get-PurviewPolicyReport { $_ }"
        Find-PurviewOwnershipViolation $scripts | Should -Match 'PolicyReport.ps1'
    }

    It 'binds a temporary route to its caller and rejects duplicate, moved and stale exceptions' {
        $exception = "$transport Invoke-PurviewRegisteredRoute comparison GetDlpSetting"
        $scripts[$transport] = Get-ExampleAst 'function Invoke-PurviewRegisteredRoute { if ($Name -eq "GetDlpSetting") { return 1 } }'
        Find-PurviewOwnershipViolation $scripts @($exception) | Should -BeNullOrEmpty
        $scripts[$transport] = Get-ExampleAst 'function Invoke-PurviewRegisteredRoute { if ($Name -eq "GetDlpSetting") {}; if ($Name -eq "GetDlpSetting") {} }'
        Find-PurviewOwnershipViolation $scripts @($exception) | Should -Match 'selects feature route'
        $scripts[$transport] = Get-ExampleAst 'function Invoke-PurviewRegisteredRoute { "GetDlpSetting" }'
        @(Find-PurviewOwnershipViolation $scripts @($exception)).Count | Should -Be 2
        $scripts[$transport] = Get-ExampleAst 'function Get-PurviewOther { if ($Name -eq "GetDlpSetting") {} }'
        $errors = @(Find-PurviewOwnershipViolation $scripts @($exception))
        $errors.Count | Should -Be 2
        $errors[0] | Should -Match 'selects feature route'
        $errors[1] | Should -Match 'Unused ownership exception'
    }

    It 'rejects feature selection inside transport via <_>' -ForEach @(
        'switch ($Service) { "Dlp" { return 1 } }'
        '$request = @{ Name = "GetDlpSetting" }'
        'if ($Name -eq "GetNewFeature") { return 1 }'
    ) {
        $scripts[$transport] = Get-ExampleAst "function Get-PurviewOther { $_ }"
        Find-PurviewOwnershipViolation $scripts | Should -Match 'transport switch|feature route'
    }

    It 'pins the public call to its actual file and caller and allows public composition' {
        $exception = "$feature Get-PurviewValue Get-PurviewExample"
        $scripts[$feature] = Get-ExampleAst 'function Get-PurviewValue { Get-PurviewExample }'
        $scripts[$public] = Get-ExampleAst 'function Get-PurviewExample {}'
        Find-PurviewOwnershipViolation $scripts @($exception) | Should -BeNullOrEmpty
        $scripts[$feature] = Get-ExampleAst 'function Get-PurviewOther { Get-PurviewExample }'
        @(Find-PurviewOwnershipViolation $scripts @($exception)).Count | Should -Be 2
    }

    It 'limits import-time state to the named initializer' {
        $exception = "$feature init " + '$state'
        $scripts[$feature] = Get-ExampleAst '$state = @{}; function Get-PurviewValue {}'
        Find-PurviewOwnershipViolation $scripts @($exception) | Should -BeNullOrEmpty
        $scripts[$feature] = Get-ExampleAst '$state = @{}; $extra = 1; function Get-PurviewValue {}'
        Find-PurviewOwnershipViolation $scripts @($exception) | Should -Match 'import-time'
    }

    It 'keeps the public HTTP boundary even for qualified aliases' {
        $scripts[$public] = Get-ExampleAst 'function Get-PurviewExample { Microsoft.PowerShell.Utility\irm $uri }'
        Find-PurviewOwnershipViolation $scripts | Should -Match 'directly calls HTTP'
    }
}
