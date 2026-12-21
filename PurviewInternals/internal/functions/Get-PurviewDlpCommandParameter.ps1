function Get-PurviewDlpCommandParameter {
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

    if ($parameters.ContainsKey('AdvancedRule')) {
        $rule = $parameters.AdvancedRule
        $baseValue = $rule
        if ($null -ne $rule) {
            $baseValue = $rule.PSObject.BaseObject
        }
        if ($baseValue -is [string] -or $null -eq $rule) {
            if ([string]::IsNullOrWhiteSpace($baseValue)) {
                throw 'AdvancedRule requires nonempty JSON.'
            }
            try {
                $document = [System.Text.Json.JsonDocument]::Parse([string]$baseValue)
                $document.Dispose()
            }
            catch {
                Remove-PurviewRequestErrorRecord -Record $_
                throw 'AdvancedRule contains invalid JSON.'
            }
            $parameters.AdvancedRule = $baseValue
        }
        elseif ($rule -is [System.Collections.IDictionary] -or $rule -is [pscustomobject] -or $rule -is [array]) {
            $parameters.AdvancedRule = ConvertTo-PurviewRequestJson -InputObject $rule -Depth 20 -Description 'AdvancedRule'
        }
        else {
            throw 'AdvancedRule requires JSON text, an object, or an array.'
        }
    }

    $reservedNames = @('Identity') + @($Command.Parameters.Keys) + @($Command.Parameters.Values.Aliases)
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
