function Get-PurviewHtmlFormPost {
    param($Response, [uri]$BaseUri)

    if ([string]::IsNullOrWhiteSpace($Response.Content)) { return }
    if (-not $BaseUri) {
        $BaseUri = $Response.BaseResponse.RequestMessage.RequestUri ?? $Response.BaseResponse.ResponseUri
    }

    # Skip comments and raw-text elements so their contents cannot contribute form fields.
    $pattern = @'
(?isx)
    <!-- .*? (?: --> | \z )
  | <(?<raw>script|style|textarea|title|template)\b (?:"[^"]*"|'[^']*'|[^"'>])*>
        .*? (?: </\k<raw>\s*> | \z )
  | <(?<close>/)?(?<tag>form|input)(?=\s|/?>)
        (?<attributes>(?:"[^"]*"|'[^']*'|[^"'>])*)>
  | </?[a-z][a-z0-9:-]*(?=\s|/?>) (?:"[^"]*"|'[^']*'|[^"'>])*>
'@
    $attributePattern = '\s+(?<name>[^\s=/"''<>]+)(?:\s*=\s*(?:"(?<value>[^"]*)"|''(?<value>[^'']*)''|(?<value>[^\s"''=<>]+)))?'
    $form = $null
    foreach ($token in [regex]::Matches($Response.Content, $pattern)) {
        $tag = $token.Groups['tag'].Value
        if (-not $tag) { continue }
        if ($token.Groups['close'].Success) {
            if ($tag -eq 'form' -and $form) {
                $form
                $form = $null
            }
            continue
        }
        if ($tag -eq 'input' -and -not $form) { continue }

        $attributes = @{}
        foreach ($attribute in [regex]::Matches($token.Groups['attributes'].Value, $attributePattern)) {
            $name = $attribute.Groups['name'].Value
            if (-not $attributes.ContainsKey($name)) {
                $attributes[$name] = [Net.WebUtility]::HtmlDecode($attribute.Groups['value'].Value)
            }
        }

        if ($tag -eq 'form') {
            if ($form) { throw 'Authentication returned nested HTML forms.' }
            $action = $null
            if (-not [string]::IsNullOrWhiteSpace($attributes.action)) {
                if ($BaseUri) { $null = [uri]::TryCreate($BaseUri, $attributes.action, [ref]$action) }
                else { $null = [uri]::TryCreate($attributes.action, [UriKind]::Absolute, [ref]$action) }
            }
            $form = [pscustomobject]@{ Action = $action; Fields = @{}; HiddenFields = @{} }
            continue
        }

        if (-not $attributes.name -or $attributes.ContainsKey('form') -or $attributes.ContainsKey('disabled')) { continue }
        if ($form.Fields.ContainsKey($attributes.name)) { throw 'Authentication returned duplicate HTML form fields.' }
        $form.Fields[$attributes.name] = $attributes.value
        if ($attributes.type -eq 'hidden') { $form.HiddenFields[$attributes.name] = $attributes.value }
    }
}

function Test-PurviewPortalCallbackField {
    param([hashtable]$Fields)

    foreach ($name in 'code', 'id_token', 'state', 'session_state') {
        if ($null -eq $Fields -or [string]::IsNullOrWhiteSpace([string]$Fields[$name])) { return $false }
    }
    return $true
}

function Get-PurviewPortalCallbackForm {
    param([object[]]$Forms)

    $candidates = @($Forms | Where-Object {
        $fields = $_.HiddenFields
        (Test-PurviewPortalCallbackField -Fields $fields) -or
            ((Test-PurviewAuthCallbackUri -Uri $_.Action) -and
                ($fields.ContainsKey('code') -or $fields.ContainsKey('id_token') -or $fields.ContainsKey('session_state')))
    })
    if ($candidates.Count -gt 1) { throw 'Authentication returned ambiguous Purview callback forms.' }
    if ($candidates.Count -eq 0) { return }

    $form = $candidates[0]
    if (-not (Test-PurviewAuthCallbackUri -Uri $form.Action) -or $form.Action.Query) {
        throw 'Entra returned an unexpected Purview callback destination.'
    }
    if (-not (Test-PurviewPortalCallbackField -Fields $form.HiddenFields)) {
        throw 'Authentication returned an incomplete Purview callback form.'
    }
    return $form
}
