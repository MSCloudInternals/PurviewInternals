function ConvertFrom-PurviewAuthQueryString {
    param([string]$Query)

    $parameters = [System.Collections.Specialized.NameValueCollection]::new([StringComparer]::OrdinalIgnoreCase)
    $queryText = $Query -replace '^\?', ''
    if (-not $queryText) { return ,$parameters }

    foreach ($pair in ($queryText -split '&')) {
        $separator = $pair.IndexOf('=')
        if ($separator -lt 0) {
            $parameters.Add([NullString]::Value, [uri]::UnescapeDataString($pair.Replace('+', ' ')))
            continue
        }
        $name = [uri]::UnescapeDataString($pair.Substring(0, $separator).Replace('+', ' '))
        $value = [uri]::UnescapeDataString($pair.Substring($separator + 1).Replace('+', ' '))
        $parameters.Add($name, $value)
    }
    return ,$parameters
}
