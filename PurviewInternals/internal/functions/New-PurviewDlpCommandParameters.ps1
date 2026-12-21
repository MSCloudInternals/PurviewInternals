function New-PurviewDlpCommandParameters {
    param(
        [System.Management.Automation.CommandInfo]$Command,

        [System.Collections.IDictionary]$BoundParameters
    )

    $localParameters = @('AdditionalParameters', 'TenantId', 'PassThru') +
        [System.Management.Automation.PSCmdlet]::CommonParameters +
        [System.Management.Automation.PSCmdlet]::OptionalCommonParameters
    $parameters = @{}
    foreach ($key in $BoundParameters.Keys) {
        if ($key -notin $localParameters) {
            $parameters[$key] = $BoundParameters[$key]
        }
    }

    if ($parameters.ContainsKey('AdvancedRule') -and
        ($parameters.AdvancedRule -is [System.Collections.IDictionary] -or
         $parameters.AdvancedRule -is [pscustomobject] -or $parameters.AdvancedRule -is [array])) {
        $parameters.AdvancedRule = ConvertTo-Json -InputObject $parameters.AdvancedRule -Depth 20 -Compress -ErrorAction Stop
    }

    $reservedNames = @($Command.Parameters.Keys) + @($Command.Parameters.Values.Aliases)
    $additionalParameters = $BoundParameters['AdditionalParameters'] ?? @{}
    foreach ($entry in $additionalParameters.GetEnumerator()) {
        if ($entry.Key -isnot [string] -or [string]::IsNullOrWhiteSpace($entry.Key) -or $entry.Key -ne $entry.Key.Trim()) {
            throw 'AdditionalParameters keys must be nonblank parameter names without surrounding whitespace.'
        }
        if ($entry.Key -in $reservedNames -or $parameters.ContainsKey($entry.Key)) {
            throw 'AdditionalParameters contains a duplicate or reserved parameter name. Use the typed parameters when available.'
        }

        $parameters[$entry.Key] = $entry.Value
    }

    return $parameters
}
