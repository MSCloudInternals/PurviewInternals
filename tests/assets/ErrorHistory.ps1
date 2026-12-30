# Callers save and restore the original history in a finally block.
function Initialize-FullErrorHistory {
    $global:Error.Clear()
    foreach ($number in 1..256) {
        Write-Error "entry$number" -ErrorAction SilentlyContinue
    }
    $global:Error.Count | Should -Be 256
    $global:Error.ToArray()
}

function Assert-ErrorHistory {
    param([object[]]$Expected, [int]$Offset = 0)

    $global:Error.Count | Should -Be ($Expected.Count + $Offset)
    # Compare every reference without invoking Pester once per entry.
    for ($index = 0; $index -lt $Expected.Count; $index++) {
        if (-not [object]::ReferenceEquals($global:Error[$index + $Offset], $Expected[$index])) {
            throw "Error history changed at index $($index + $Offset)."
        }
    }
}
