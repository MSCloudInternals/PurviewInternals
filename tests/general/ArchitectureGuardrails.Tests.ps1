Describe 'PurviewInternals architecture guardrails' {
    BeforeAll {
        $moduleRoot = Join-Path $PSScriptRoot '../../PurviewInternals'
        $moduleFiles = Get-ChildItem -LiteralPath $moduleRoot -File -Recurse -Force -ErrorAction Stop
    }

    It 'parses every module script without errors' {
        $violations = foreach ($file in $moduleFiles | Where-Object Extension -eq '.ps1') {
            $parseErrors = $null
            $null = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$parseErrors)
            foreach ($parseError in $parseErrors) {
                '{0}:{1}: {2}' -f $file.FullName, $parseError.Extent.StartLineNumber, $parseError.Message
            }
        }
        $violations | Should -BeNullOrEmpty
    }

    It 'lists exactly the public function filenames in FunctionsToExport' {
        $publicFunctions = @(Get-ChildItem -LiteralPath (Join-Path $moduleRoot 'functions') -Filter '*.ps1' -File -Force -ErrorAction Stop |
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

    It 'has no System.Web.HttpUtility references in module files' {
        $violations = $moduleFiles | Select-String -SimpleMatch 'System.Web.HttpUtility' -ErrorAction Stop |
            ForEach-Object { '{0}:{1}: {2}' -f $_.Path, $_.LineNumber, $_.Line.Trim() }
        $violations | Should -BeNullOrEmpty
    }

    It 'passes PSScriptAnalyzer without errors or warnings' -Skip:($env:CI -ne 'true' -and -not (Get-Module -ListAvailable -Name PSScriptAnalyzer)) {
        Get-Module -ListAvailable -Name PSScriptAnalyzer | Should -Not -BeNullOrEmpty -Because 'CI must install PSScriptAnalyzer'
        $violations = Invoke-ScriptAnalyzer -Path $moduleRoot -Recurse -Severity Error,Warning -ErrorAction Stop |
            ForEach-Object { '{0}:{1}: {2} {3}: {4}' -f $_.ScriptPath, $_.Line, $_.Severity, $_.RuleName, $_.Message }
        $violations | Should -BeNullOrEmpty
    }
}
