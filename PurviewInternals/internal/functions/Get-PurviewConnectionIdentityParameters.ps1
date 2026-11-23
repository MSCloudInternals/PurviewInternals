function Get-PurviewConnectionIdentityParameters {
    param(
        [System.Collections.IDictionary]$BoundParameters
    )

    $hasUsername = $BoundParameters.ContainsKey('ExpectedUsername')
    $hasTenantId = $BoundParameters.ContainsKey('ExpectedTenantId')
    if (-not $hasUsername -and -not $hasTenantId) {
        return @{}
    }

    if (-not $hasUsername -or [string]::IsNullOrWhiteSpace($BoundParameters['ExpectedUsername']) -or
        -not $hasTenantId -or $BoundParameters['ExpectedTenantId'] -eq [guid]::Empty) {
        throw 'Supply both -ExpectedUsername and -ExpectedTenantId to verify a Purview connection.'
    }

    if ($BoundParameters['SkipValidation']) {
        throw 'Identity verification requires connection validation. Remove -SkipValidation.'
    }

    $requestedTenantId = $BoundParameters['TenantId']
    $parsedTenantId = [guid]::Empty
    if ($requestedTenantId -and
        (-not [guid]::TryParse($requestedTenantId, [ref]$parsedTenantId) -or
         $parsedTenantId -ne $BoundParameters['ExpectedTenantId'])) {
        throw 'Use the same tenant for -TenantId and -ExpectedTenantId, or omit the tenant routing hint.'
    }

    return @{
        ExpectedUsername = $BoundParameters['ExpectedUsername']
        ExpectedTenantId = $BoundParameters['ExpectedTenantId']
    }
}
