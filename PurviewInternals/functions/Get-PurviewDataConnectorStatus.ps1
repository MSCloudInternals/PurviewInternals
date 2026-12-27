function Get-PurviewDataConnectorStatus {
    <#
    .SYNOPSIS
    Gets data connector status from Purview.

    .EXAMPLE
    Get-PurviewDataConnectorStatus

    Reports connector availability and setup progress before you configure a data source.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantName,

        [string]$TenantId
    )

    function Resolve-PurviewDataConnectorStatusTenantName {
        param(
            [string]$RequestedTenantName,
            [string]$RequestedTenantId
        )

        if (-not [string]::IsNullOrWhiteSpace($RequestedTenantName)) {
            return $RequestedTenantName
        }

        $account = Get-PurviewAccount -TenantId $RequestedTenantId
        $resolvedTenantName = [string]$account.TenantProperties.displayName
        if ([string]::IsNullOrWhiteSpace($resolvedTenantName)) {
            $resolvedTenantName = [string]$account.TenantProperties.name
        }
        if ([string]::IsNullOrWhiteSpace($resolvedTenantName)) {
            throw 'Unable to resolve the tenant display name required by the My connectors provisioning route. Pass -TenantName explicitly.'
        }

        return $resolvedTenantName
    }

    function Get-PurviewDataConnectorStatusPath {
        param(
            [Parameter(Mandatory)]
            [string]$BasePath
        )

        return '{0}?correlationId={1}&locale=en-us' -f $BasePath, [uri]::EscapeDataString(([guid]::NewGuid()).Guid)
    }

    function Get-PurviewDataConnectorStatusErrorMessage {
        param(
            $Response
        )

        if ($null -eq $Response) {
            return $null
        }

        if ($Response.PSObject.Properties['ErrorMessage'] -and -not [string]::IsNullOrWhiteSpace([string]$Response.ErrorMessage)) {
            return [string]$Response.ErrorMessage
        }

        return $null
    }

    function ConvertTo-PurviewDataConnectorStatusJobRecord {
        param(
            [Parameter(Mandatory)]
            $Job
        )

        return [pscustomobject][ordered]@{
            Name = if ($Job.PSObject.Properties['Name']) { [string]$Job.Name } else { $null }
            Id   = if ($Job.PSObject.Properties['Id']) { [string]$Job.Id } else { $null }
            Raw  = $Job
        }
    }

    function ConvertTo-PurviewDataConnectorStatusInUseJobName {
        param(
            $AlreadyInUseJobNames
        )

        if ($null -eq $AlreadyInUseJobNames) {
            return @()
        }

        return @(
            $AlreadyInUseJobNames.PSObject.Properties.Name |
                Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
                Sort-Object -Unique
        )
    }

    $resolvedTenantName = Resolve-PurviewDataConnectorStatusTenantName -RequestedTenantName $TenantName -RequestedTenantId $TenantId
    $catalogHeaders = Get-PurviewPageHeader -Page 'DataConnector' -TenantId $TenantId
    $headers = Get-PurviewPageHeader -Page 'DataConnectorStatus' -TenantId $TenantId
    $tenantLicenseRoute = Get-PurviewRegisteredRoute -Name 'GetPurviewDataConnectorTenantLicense'
    $provisioningRoute = Get-PurviewRegisteredRoute -Name 'GetPurviewDataConnectorProvisioningInfo'
    $licenseRoute = Get-PurviewRegisteredRoute -Name 'GetPurviewDataConnectorLicenseStatus'
    $jobRoute = Get-PurviewRegisteredRoute -Name 'GetPurviewDataConnectorJob'

    $tenantLicenseResponse = Invoke-PurviewProxyRequest -Path ([string]$tenantLicenseRoute.path) -Method ([string]$tenantLicenseRoute.method) -Headers $catalogHeaders -TenantId $TenantId
    $tenantLicenseError = Get-PurviewDataConnectorStatusErrorMessage -Response $tenantLicenseResponse
    if (-not [string]::IsNullOrWhiteSpace($tenantLicenseError)) {
        throw "Purview data connector tenant license details are unavailable. $tenantLicenseError"
    }

    $provisioningResponse = Invoke-PurviewProxyRequest -Path (Get-PurviewDataConnectorStatusPath -BasePath ([string]$provisioningRoute.path)) -Method ([string]$provisioningRoute.method) -Headers $headers -TenantId $TenantId -Body ([ordered]@{
            TenantName = $resolvedTenantName
        }) -ContentType ([string]$provisioningRoute.contentType)
    $provisioningError = Get-PurviewDataConnectorStatusErrorMessage -Response $provisioningResponse
    if (-not [string]::IsNullOrWhiteSpace($provisioningError)) {
        throw "Purview data connector status provisioning details are unavailable. $provisioningError"
    }

    $licenseResponse = Invoke-PurviewProxyRequest -Path (Get-PurviewDataConnectorStatusPath -BasePath ([string]$licenseRoute.path)) -Method ([string]$licenseRoute.method) -Headers $headers -TenantId $TenantId
    $licenseError = Get-PurviewDataConnectorStatusErrorMessage -Response $licenseResponse
    if (-not [string]::IsNullOrWhiteSpace($licenseError)) {
        throw "Purview data connector status license details are unavailable. $licenseError"
    }

    $jobResponse = Invoke-PurviewProxyRequest -Path (Get-PurviewDataConnectorStatusPath -BasePath ([string]$jobRoute.path)) -Method ([string]$jobRoute.method) -Headers $headers -TenantId $TenantId
    $jobError = Get-PurviewDataConnectorStatusErrorMessage -Response $jobResponse
    if (-not [string]::IsNullOrWhiteSpace($jobError)) {
        throw "Purview data connector status job details are unavailable. $jobError"
    }

    $provisioningResult = if ($provisioningResponse.PSObject.Properties['Results']) { $provisioningResponse.Results } else { $null }
    $jobs = if ($jobResponse.PSObject.Properties['Results']) { @($jobResponse.Results) } else { @() }
    $jobRecords = @($jobs | ForEach-Object { ConvertTo-PurviewDataConnectorStatusJobRecord -Job $_ })
    $inUseJobNames = ConvertTo-PurviewDataConnectorStatusInUseJobName -AlreadyInUseJobNames $provisioningResult.AlreadyInUseJobNames
    $hasValidLicense = $true -eq (ConvertFrom-PurviewBooleanValue $licenseResponse.Results)
    $tenantLicense = if ($tenantLicenseResponse.PSObject.Properties['License']) { [string]$tenantLicenseResponse.License } else { $null }
    $canUseConnectorService = $true -eq (ConvertFrom-PurviewBooleanValue $provisioningResult.CanUseConnectorService)
    $hasStorageAccount = $true -eq (ConvertFrom-PurviewBooleanValue $provisioningResult.HasStorageAccount)

    return [pscustomobject][ordered]@{
        TenantName              = $resolvedTenantName
        TenantLicense           = $tenantLicense
        HasValidLicense         = $hasValidLicense
        CanUseConnectorService  = $canUseConnectorService
        HasStorageAccount       = $hasStorageAccount
        IsReady                 = ($hasValidLicense -and $canUseConnectorService -and $hasStorageAccount)
        InUseJobCount           = $inUseJobNames.Count
        InUseJobNames           = $inUseJobNames
        JobCount                = $jobRecords.Count
        Jobs                    = $jobRecords
        Raw                     = [pscustomobject]@{
            TenantLicense = $tenantLicenseResponse
            Provisioning = $provisioningResponse
            License      = $licenseResponse
            Jobs         = $jobResponse
        }
    }
}
