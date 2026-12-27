# A loaded WebRequestSession type can outlive the Utility commands after a forced reimport.
# Embedded runspaces can already provide these commands through a snap-in.
if (-not (Get-Command -Name ConvertFrom-Json -CommandType Cmdlet -ListImported -ErrorAction Ignore)) {
    Import-Module Microsoft.PowerShell.Utility -Scope Local -ErrorAction Stop
}

foreach ($directory in 'internal/functions', 'functions') {
    foreach ($file in Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot $directory) -Filter *.ps1 -File -Recurse) {
        . $file.FullName
    }
}
