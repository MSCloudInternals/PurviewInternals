function Invoke-PurviewRestMethod {
    [CmdletBinding(DefaultParameterSetName = 'Path')]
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

    $resolvedSurface = $Surface
    if ($resolvedSurface -eq 'Auto') {
        $pathOrUri = if ($PSCmdlet.ParameterSetName -eq 'Uri') { $Uri } else { $Path }
        if ($pathOrUri -match '^https://api\.purview-service\.microsoft\.com/' -or $pathOrUri -match '^/account\b' -or $pathOrUri -match '^/provisioning\b' -or $pathOrUri -match '^/api/gateway/' -or $pathOrUri -match '^/catalog/api/') {
            $resolvedSurface = 'Service'
        }
        elseif ($pathOrUri -match '^/share/receivedShares/detached(?:\?|\z)') {
            $resolvedSurface = 'Service'
        }
        elseif ($pathOrUri -match '/api/' -and $pathOrUri -notmatch '/apiproxy/') {
            $resolvedSurface = 'Portal'
        }
        else {
            $resolvedSurface = 'Proxy'
        }
    }

    if ($resolvedSurface -eq 'Portal') {
        if ($PSCmdlet.ParameterSetName -eq 'Uri') {
            return Invoke-PurviewPortalRequest -Uri $Uri -Method $Method -Headers $Headers -Body $Body -ContentType $ContentType -WebSession $WebSession -RawResponse:$RawResponse
        }

        return Invoke-PurviewPortalRequest -Path $Path -Method $Method -Headers $Headers -Body $Body -ContentType $ContentType -WebSession $WebSession -RawResponse:$RawResponse
    }

    if ($resolvedSurface -eq 'Service') {
        if ($PSBoundParameters.ContainsKey('WebSession')) {
            throw 'Invoke-PurviewRestMethod does not accept -WebSession when -Surface Service is selected.'
        }

        if ($PSCmdlet.ParameterSetName -eq 'Uri') {
            return Invoke-PurviewServiceRequest -Uri $Uri -Method $Method -Headers $Headers -TenantId $TenantId -Body $Body -ContentType $ContentType -RawResponse:$RawResponse
        }

        return Invoke-PurviewServiceRequest -Path $Path -Method $Method -Headers $Headers -TenantId $TenantId -Body $Body -ContentType $ContentType -RawResponse:$RawResponse
    }

    if ($PSCmdlet.ParameterSetName -eq 'Uri') {
        return Invoke-PurviewProxyRequest -Uri $Uri -Method $Method -Headers $Headers -TenantId $TenantId -Body $Body -ContentType $ContentType -WebSession $WebSession -RawResponse:$RawResponse
    }

    return Invoke-PurviewProxyRequest -Path $Path -Method $Method -Headers $Headers -TenantId $TenantId -Body $Body -ContentType $ContentType -WebSession $WebSession -RawResponse:$RawResponse
}
