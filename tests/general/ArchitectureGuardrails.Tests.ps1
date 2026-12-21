using namespace System.Management.Automation
using namespace System.Management.Automation.Language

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
        $publicScripts = $moduleScripts | Where-Object { $_.File.Extension -eq '.ps1' -and $_.File.Directory.FullName -eq $publicRoot }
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
        $publicFunctions = @(Get-ChildItem -LiteralPath (Join-Path $moduleRoot 'functions') -Filter '*.ps1' -Recurse -File -Force -ErrorAction Stop |
            ForEach-Object BaseName)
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

    It 'declares singular output types on public cmdlets and excludes hashtable types' {
        $violations = foreach ($scriptFile in $publicScripts) {
            foreach ($definition in $scriptFile.Ast.FindAll({ $args[0] -is [FunctionDefinitionAst] }, $false)) {
                $attributes = @($definition.Body.ParamBlock.Attributes | Where-Object {
                    $_.TypeName.GetReflectionAttributeType() -eq [OutputType]
                })
                if ($attributes.Count -eq 0) {
                    '{0}:{1}: Missing OutputType on {2}' -f $definition.Extent.File, $definition.Extent.StartLineNumber, $definition.Name
                }
                foreach ($attribute in $attributes) {
                    foreach ($argument in $attribute.PositionalArguments) {
                        $typeName = switch ($argument) {
                            { $_ -is [TypeExpressionAst] } { $_.TypeName.FullName }
                            { $_ -is [StringConstantExpressionAst] } { $_.Value }
                        }
                        $type = ([PSTypeName]$typeName).Type ?? ([PSTypeName]"System.Management.Automation.$typeName").Type
                        if ($type.IsArray -or $typeName -match '\[[,]*\]$' -or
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

    It 'does not call Write-Output -NoEnumerate in public cmdlets' {
        # Get-PurviewClassificationType uses a unary comma to preserve the tested
        # empty and singleton arrays returned by the classifications route.
        $violations = foreach ($scriptFile in $publicScripts) {
            $scriptFile.Ast.FindAll({
                param($node)
                $node -is [CommandAst] -and
                    $node.GetCommandName() -in 'Write-Output', 'Microsoft.PowerShell.Utility\Write-Output', 'echo', 'write' -and
                    [bool]($node.CommandElements | Where-Object {
                        $_ -is [CommandParameterAst] -and 'NoEnumerate'.StartsWith($_.ParameterName, [StringComparison]::OrdinalIgnoreCase)
                    })
            }, $true) | ForEach-Object { '{0}:{1}: {2}' -f $_.Extent.File, $_.Extent.StartLineNumber, $_.Extent.Text }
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

    It 'passes PSScriptAnalyzer without errors or warnings' -Skip:($env:CI -ne 'true' -and -not (Get-Module -ListAvailable -Name PSScriptAnalyzer)) {
        Get-Module -Name PSScriptAnalyzer -All | Where-Object Version -ne '1.25.0' | Remove-Module -Force -ErrorAction Stop
        Import-Module -Name PSScriptAnalyzer -RequiredVersion '1.25.0' -Force -ErrorAction Stop
        $violations = foreach ($file in $moduleFiles | Where-Object Extension -in '.ps1', '.psm1') {
            Invoke-ScriptAnalyzer -Path $file.FullName -Severity Error,Warning -ErrorAction Stop |
                ForEach-Object { '{0}:{1}: {2} {3}: {4}' -f $_.ScriptPath, $_.Line, $_.Severity, $_.RuleName, $_.Message }
        }
        $violations | Should -BeNullOrEmpty
    }
}
