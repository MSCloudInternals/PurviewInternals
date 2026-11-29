function Test-PurviewEndpointDlpUnallowedEntryReadback {
    param(
        [object[]]$Actual,

        [object[]]$Requested,

        [switch]$Removed
    )

    foreach ($entry in $Requested) {
        $found = $Actual | Where-Object {
            [string]$_.Raw.Value -eq [string]$entry.Value -and
            [string]$_.Raw.Executable -eq [string]$entry.Executable
        } | Select-Object -First 1

        if ([bool]$found -eq $Removed.IsPresent) {
            return $false
        }
    }

    return $true
}
