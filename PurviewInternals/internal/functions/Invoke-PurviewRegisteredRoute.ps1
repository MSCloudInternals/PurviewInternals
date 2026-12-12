function Invoke-PurviewRegisteredRoute {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [string]$TenantId,

        [hashtable]$Headers,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [object]$Body,

        [hashtable]$PlaceholderValues,

        [switch]$AllowUnstable,

        [switch]$RawResponse
    )

    $disconnectEpoch = $script:purviewDisconnectEpoch
    $route = Get-PurviewRegisteredRoute -Name $Name
    if (-not $AllowUnstable -and -not $route.stable) {
        throw "Purview route '$Name' is not marked stable in the surface registry."
    }

    $resolvedPath = [string]$route.path
    $resolvedPlaceholders = @{}
    if ($route.PSObject.Properties['defaultPlaceholderValues'] -and $route.defaultPlaceholderValues) {
        foreach ($property in $route.defaultPlaceholderValues.PSObject.Properties) {
            $resolvedPlaceholders[$property.Name] = [string]$property.Value
        }
    }
    $resolvedTenantId = $TenantId
    $independentSession = $WebSession -and -not [object]::ReferenceEquals($WebSession, $script:purviewPortalSession)
    if ($WebSession -and $route.surface -eq 'Service') {
        throw 'Purview Service routes do not accept -WebSession.'
    }
    # A tenant embedded in a registered path must agree with the request headers.
    if ($PlaceholderValues -and $resolvedPath -match '\{(?:Encoded)?TenantId\}') {
        foreach ($key in @('TenantId', 'EncodedTenantId')) {
            if (-not $PlaceholderValues.ContainsKey($key)) { continue }
            $value = [string]$PlaceholderValues[$key]
            if ($key -eq 'EncodedTenantId') { $value = [uri]::UnescapeDataString($value) }
            if ([string]::IsNullOrWhiteSpace($value) -or
                (-not [string]::IsNullOrWhiteSpace($resolvedTenantId) -and $resolvedTenantId -ne $value)) {
                throw "Purview route '$Name' has a conflicting tenant placeholder."
            }
            $resolvedTenantId = $value
        }
    }
    if (-not $independentSession -and [string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        $connection = Get-PurviewConnection
        if ($connection -and $connection.PSObject.Properties['TenantId'] -and -not [string]::IsNullOrWhiteSpace([string]$connection.TenantId)) {
            $resolvedTenantId = [string]$connection.TenantId
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        $encodedTenantId = [uri]::EscapeDataString($resolvedTenantId)
        $resolvedPlaceholders['TenantId'] = $resolvedTenantId
        $resolvedPlaceholders['tenantId'] = $resolvedTenantId
        $resolvedPlaceholders['EncodedTenantId'] = $encodedTenantId
        $resolvedPlaceholders['encodedTenantId'] = $encodedTenantId
    }

    if ($PlaceholderValues) {
        foreach ($entry in @($PlaceholderValues.GetEnumerator())) {
            $resolvedPlaceholders[[string]$entry.Key] = [string]$entry.Value
        }
    }

    foreach ($placeholderName in @($resolvedPlaceholders.Keys)) {
        $resolvedPath = $resolvedPath.Replace("{$placeholderName}", [string]$resolvedPlaceholders[$placeholderName])
    }

    if ($resolvedPath -match '\{(?:Encoded)?TenantId\}') {
        throw "Purview route '$Name' requires a tenant ID."
    }

    $invokeParams = @{
        Path        = $resolvedPath
        Method      = [string]$route.method
        Headers     = $Headers
        RawResponse = $RawResponse
    }

    if ($PSBoundParameters.ContainsKey('WebSession')) {
        $invokeParams.WebSession = $WebSession
    }

    if (-not [string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        $invokeParams.TenantId = $resolvedTenantId
    }

    if ($PSBoundParameters.ContainsKey('Body')) {
        $invokeParams.Body = $Body
    }
    elseif ($route.PSObject.Properties.Name -contains 'body') {
        $invokeParams.Body = $route.body
    }

    if ($route.PSObject.Properties.Name -contains 'contentType') {
        $invokeParams.ContentType = [string]$route.contentType
    }

    if ($route.PSObject.Properties.Name -contains 'resource') {
       $invokeParams.Resource = [string]$route.resource
    }

    if ($route.PSObject.Properties.Name -contains 'serviceType') {
       $invokeParams.ServiceType = [string]$route.serviceType
    }

    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch
    switch ([string]$route.surface) {
       'Portal' {
           return Invoke-PurviewPortalRequest @invokeParams
       }
       'Proxy' {
           if ($Name -eq 'GetMipSavedQueries') {
               # Use the native page context rather than adding generic proxy headers.
               return Invoke-PurviewPageRequest -ContentExplorer -Method Get -Path "/apiproxy$resolvedPath" -Headers $Headers -WebSession $WebSession -RawResponse:$RawResponse
           }
           if ($route.PSObject.Properties['tenantQueryParameterName']) {
               $invokeParams.TenantQueryParameterName = [string]$route.tenantQueryParameterName
           }
           if ($Name -eq 'GetAuditEnabled') {
               # Preserve singleton JSON arrays so status validation can reject them.
               return ,(Invoke-PurviewProxyRequest @invokeParams -PreserveJsonArray)
           }
           if ($Name -eq 'GetAuditLogSearch') {
               return ,(Invoke-PurviewProxyRequest @invokeParams -PreserveJsonArray -OpaqueJsonProperty continuationToken)
           }
            if ($Name -eq 'GetPurviewClassificationType') {
                # Keep the top-level JSON shape for validation by the caller.
                return ,(Invoke-PurviewProxyRequest @invokeParams -PreserveJsonArray -PreserveJsonDateStrings -JsonAsHashtable)
            }
           if ($Name -eq 'GetDlpSetting') {
               # Set-PolicyConfig echoes WhenChangedUTC as an opaque wire string.
               $invokeParams.PreserveJsonDateStrings = $true
           }
           if ($Name -eq 'GetCopilotDataShareSettings') {
               # Optional settings maps can contain opaque strings.
               $invokeParams.PreserveJsonDateStrings = $true
           }
           if ($Name -in 'GetPurviewDeviceOnboardingPackage', 'GetPurviewDeviceOffboardingPackage') {
               # Keep singleton arrays intact so the package cmdlet can reject them.
               return ,(Invoke-PurviewProxyRequest @invokeParams -PreserveJsonArray)
           }
           return Invoke-PurviewProxyRequest @invokeParams
       }
       'Service' {
           $serviceInvokeParams = @{}
           foreach ($key in @('Path', 'Method', 'Headers', 'TenantId', 'Body', 'ContentType', 'Resource', 'ServiceType', 'RawResponse')) {
               if ($invokeParams.ContainsKey($key)) {
                   $serviceInvokeParams[$key] = $invokeParams[$key]
               }
           }

           if ($Name -eq 'GetPurviewCatalogOverview') {
               return ,(Invoke-PurviewServiceRequest @serviceInvokeParams -PreserveJsonArray)
           }
           return Invoke-PurviewServiceRequest @serviceInvokeParams
       }
       default {
           throw "Purview route '$Name' uses unsupported surface '$($route.surface)'."
       }
    }
}
