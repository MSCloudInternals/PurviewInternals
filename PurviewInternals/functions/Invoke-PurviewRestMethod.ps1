function Invoke-PurviewRestMethod {
    <#
    .SYNOPSIS
    Sends a request to a Purview portal, proxy or service route.

    .EXAMPLE
    Invoke-PurviewRestMethod -Surface Proxy -Path '/example' -Method Delete -WhatIf

    Shows the selected surface and target without sending a DELETE request. Omit sensitive query values from examples and logs.
    #>
    [CmdletBinding(DefaultParameterSetName = 'Path', SupportsShouldProcess)]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Path')]
        [string]$Path,

        [Parameter(Mandatory, ParameterSetName = 'Uri')]
        [string]$Uri,

        [ValidateSet('Auto', 'Portal', 'Proxy', 'Service')]
        [string]$Surface = 'Auto',

        [ValidateSet('Get', 'Post', 'Put', 'Patch', 'Delete')]
        [string]$Method = 'Get',

        [hashtable]$Headers,

        [string]$TenantId,

        $Body,

        [string]$ContentType,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [switch]$RawResponse
    )

    $pathOrUri = if ($PSCmdlet.ParameterSetName -eq 'Uri') { $Uri } else { $Path }
    $resolvedSurface = $Surface
    if ($resolvedSurface -eq 'Auto') {
        if ($pathOrUri -match '^https://api\.purview-service\.microsoft\.com(?::443)?(?:[/?]|\z)' -or
            $pathOrUri -match '^/account\b' -or $pathOrUri -match '^/provisioning\b' -or $pathOrUri -match '^/api/gateway/' -or $pathOrUri -match '^/catalog/api/') {
            $resolvedSurface = 'Service'
        }
        elseif ($pathOrUri -match '^/share/receivedShares/detached(?:\?|\z)') {
            $resolvedSurface = 'Service'
        }
        elseif ($pathOrUri -match '^(?:https://purview\.microsoft\.com(?::443)?)?/api/') {
            $resolvedSurface = 'Portal'
        }
        else {
            $resolvedSurface = 'Proxy'
        }
    }

    if ($Method -ne 'Get' -and -not $PSCmdlet.ShouldProcess(
            "$resolvedSurface $($pathOrUri.Split('?')[0])", "Send Purview $Method request")) {
        return
    }

    $requestParams = @{
        Method      = $Method
        Headers     = $Headers
        TenantId    = $TenantId
        RawResponse = $RawResponse
    }

    foreach ($key in @($PSCmdlet.ParameterSetName, 'Body', 'ContentType')) {
        if ($PSBoundParameters.ContainsKey($key)) {
            $requestParams[$key] = $PSBoundParameters[$key]
        }
    }

    if ($resolvedSurface -eq 'Portal') {
        return Invoke-PurviewPortalRequest @requestParams -WebSession $WebSession
    }

    if ($resolvedSurface -eq 'Service') {
        if ($PSBoundParameters.ContainsKey('WebSession')) {
            throw 'Invoke-PurviewRestMethod does not accept -WebSession when -Surface Service is selected.'
        }

        return Invoke-PurviewServiceRequest @requestParams
    }

    # Direct proxy paths historically preserve case names. URI reads use standard decoding.
    if ($Path -like '*/aedmcc/ediscovery/v1/purviewcases*') {
        $requestParams.PreserveJsonNames = $true
    }
    return Invoke-PurviewProxyRequest @requestParams -WebSession $WebSession
}
