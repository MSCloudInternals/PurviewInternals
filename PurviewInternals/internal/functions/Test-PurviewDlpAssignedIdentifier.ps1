function Test-PurviewDlpAssignedIdentifier {
    param([string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return $false
    }

    # Exchange can emit an empty GUID before assigning an identifier.
    $identifier = [guid]::Empty
    return -not [guid]::TryParse($Value, [ref]$identifier) -or $identifier -ne [guid]::Empty
}
