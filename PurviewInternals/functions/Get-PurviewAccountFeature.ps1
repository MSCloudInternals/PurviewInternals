function Get-PurviewAccountFeature {
    <#
    .SYNOPSIS
    Gets account features from Purview.

    .EXAMPLE
    Get-PurviewAccountFeature -EnabledOnly

    Lists enabled features from the default feature set.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string[]]$Name,

        [switch]$EnabledOnly,

        [switch]$DisabledOnly,

        [string]$TenantId
    )

    if ($EnabledOnly -and $DisabledOnly) {
        throw 'Specify either -EnabledOnly or -DisabledOnly, not both.'
    }

    $route = Get-PurviewRegisteredRoute -Name 'GetPurviewAccountFeature'
    [string[]]$featureNames = if ($PSBoundParameters.ContainsKey('Name') -and $Name.Count -gt 0) {
        @($Name)
    }
    else {
        @($route.body.features)
    }

    $response = Invoke-PurviewServiceRequest -Method Post -PreserveJsonArray -Path ([string]$route.path) -TenantId $TenantId -Body @{
        features = $featureNames
    } -ContentType ([string]$route.contentType)

    if ($response.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject] -or
        $response.features.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject]) {
        throw 'Purview returned an invalid account feature response.'
    }

    $features = foreach ($featureName in $featureNames) {
        $feature = $response.features.PSObject.Properties[$featureName]
        $value = $feature.Value
        $enabled = $false
        if ($value -is [bool]) {
            $enabled = $value
        }
        elseif ($null -ne $feature -and ($value -isnot [string] -or -not [bool]::TryParse($value, [ref]$enabled))) {
            throw 'Purview returned an invalid Boolean in the account feature response.'
        }
        [pscustomobject]@{
            Name    = $featureName
            Enabled = $enabled
        }
    }

    if ($EnabledOnly) {
        return @($features | Where-Object Enabled)
    }

    if ($DisabledOnly) {
        return @($features | Where-Object { -not $_.Enabled })
    }

    return @($features)
}
