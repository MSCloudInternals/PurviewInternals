using namespace System.Management.Automation
using namespace System.Management.Automation.Language

BeforeAll {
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

    It 'gives each internal helper one owner and keeps policy dependencies one-way' {
        $internalRoot = (Get-Item (Join-Path $moduleRoot 'internal/functions')).FullName
        $internal = @($moduleScripts | Where-Object {
            $_.File.Extension -eq '.ps1' -and
                $_.File.FullName.StartsWith($internalRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::Ordinal)
        })
        $owners = @{}
        $violations = foreach ($scriptFile in $internal) {
            foreach ($definition in $scriptFile.Ast.FindAll({ $args[0] -is [FunctionDefinitionAst] }, $false)) {
                $name = $definition.Name
                if ($owners.ContainsKey($name)) {
                    "$name is defined in $($owners[$name]) and $($scriptFile.File.Name)"
                }
                $owners[$name] = $scriptFile.File.Name
            }
        }
        $violations | Should -BeNullOrEmpty
        $owners['Get-PurviewPolicyReport'] | Should -Be 'PolicyReport.ps1'
        $owners['Get-PurviewRetentionLocationAssessment'] | Should -Be 'RetentionLocation.ps1'
        $owners['Resolve-PurviewPolicyCollection'] | Should -Be 'DomainRecords.ps1'

        # Public commands compose the two domains. Shared code cannot call back into them.
        $domains = 'PolicyReport.ps1', 'RetentionLocation.ps1'
        $violations = foreach ($scriptFile in $internal) {
            $source = $scriptFile.File.Name
            foreach ($call in $scriptFile.Ast.FindAll({ $args[0] -is [CommandAst] }, $true)) {
                $name = $call.GetCommandName()
                if (-not $name) { continue }
                $name = ($name -split '\\')[-1]
                $target = $owners[$name]
                if ($target -in $domains -and $target -ne $source) {
                    "${source}:$($call.Extent.StartLineNumber) calls $name in $target"
                }
                if ($source -eq 'PolicyReport.ps1' -and $name -match '^(Invoke-Purview|Invoke-WebRequest$|Invoke-RestMethod$|iwr$|irm$)') {
                    "${source}:$($call.Extent.StartLineNumber) must project supplied records without calling $name"
                }
            }
        }
        $violations | Should -BeNullOrEmpty
    }

    It 'routes public HTTP calls through internal transport helpers' {
        $violations = foreach ($scriptFile in $publicScripts) {
            $scriptFile.Ast.FindAll({
                param($node)
                $node -is [CommandAst] -and $node.GetCommandName() -match '(^|\\)(Invoke-RestMethod|Invoke-WebRequest|irm|iwr)$'
            }, $true) | ForEach-Object { '{0}:{1}: {2}' -f $_.Extent.File, $_.Extent.StartLineNumber, $_.Extent.Text }
        }
        $violations | Should -BeNullOrEmpty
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
