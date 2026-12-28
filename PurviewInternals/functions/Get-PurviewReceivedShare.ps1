function Get-PurviewReceivedShare {
    <#
    .SYNOPSIS
    Gets received shares from Purview.

    .EXAMPLE
    Get-PurviewReceivedShare -Name 'Quarterly forecast'

    Returns matching received shares for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Id,

        [string]$Name,

        [string]$TenantId
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewReceivedShare' -TenantId $TenantId -Headers @{
        Referer = 'https://datashare.prod.ext.web.purview.azure.com/'
    }

    $shares = foreach ($share in @($response.value)) {
        $properties = if ($share.PSObject.Properties['properties']) { $share.properties } else { $null }

        [pscustomobject][ordered]@{
            Id         = if ($share.PSObject.Properties['id']) { [string]$share.id } else { $null }
            Name       = if ($share.PSObject.Properties['name']) { [string]$share.name } else { $null }
            Type       = if ($share.PSObject.Properties['type']) { [string]$share.type } else { $null }
            Status     = if ($properties -and $properties.PSObject.Properties['status']) { [string]$properties.status } else { $null }
            CreatedAt  = if ($properties -and $properties.PSObject.Properties['createdAt']) { $properties.createdAt } else { $null }
            Properties = $properties
            Raw        = $share
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Id)) {
        $shares = @($shares | Where-Object { $_.Id -eq $Id })
    }

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        return @($shares | Where-Object { $_.Name -like $Name })
    }

    return @($shares)
}
