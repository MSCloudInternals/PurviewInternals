Describe 'PurviewInternals architecture guardrails' {
    BeforeAll {
        $moduleRoot = Join-Path $PSScriptRoot '../../PurviewInternals'
        $moduleFiles = Get-ChildItem -LiteralPath $moduleRoot -File -Recurse -Force -ErrorAction Stop
        $moduleScripts = foreach ($file in $moduleFiles | Where-Object Extension -in '.ps1', '.psm1', '.psd1') {
            $parseErrors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$parseErrors)
            @{
                Ast = $ast
                ParseErrors = $parseErrors
            }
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

    It 'passes PSScriptAnalyzer without errors or warnings' -Skip:($env:CI -ne 'true' -and -not (Get-Module -ListAvailable -Name PSScriptAnalyzer)) {
        if ($env:CI -eq 'true' -or (Get-Module -ListAvailable -Name PSScriptAnalyzer | Where-Object Version -eq '1.25.0')) {
            Get-Module -Name PSScriptAnalyzer -All | Where-Object Version -ne '1.25.0' | Remove-Module -Force -ErrorAction Stop
            Import-Module -Name PSScriptAnalyzer -RequiredVersion '1.25.0' -Force -ErrorAction Stop
        }
        else {
            Import-Module -Name PSScriptAnalyzer -ErrorAction Stop
        }
        $violations = Invoke-ScriptAnalyzer -Path $moduleRoot -Recurse -Severity Error,Warning -ErrorAction Stop |
            ForEach-Object { '{0}:{1}: {2} {3}: {4}' -f $_.ScriptPath, $_.Line, $_.Severity, $_.RuleName, $_.Message }
        $violations | Should -BeNullOrEmpty
    }
}
