function Test-PurviewEndpointDlpUnallowedEntryFilter {
    param(
        [object]$Row,
        [string[]]$Name,
        [string[]]$Executable
    )

    $matchesName = -not $Name.Count -or ($Name | Where-Object { $Row.Value -like $_ } | Select-Object -First 1)
    $matchesExecutable = -not $Executable.Count -or ($Executable | Where-Object { $Row.Executable -like $_ } | Select-Object -First 1)
    return $matchesName -and $matchesExecutable
}
