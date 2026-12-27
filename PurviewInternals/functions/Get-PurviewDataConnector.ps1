function Get-PurviewDataConnector {
    <#
    .SYNOPSIS
    Gets data connectors from Purview.

    .EXAMPLE
    Get-PurviewDataConnector -Name 'Trade archive'

    Returns matching data connectors for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$Category,

        [string]$ConnectorCategory,

        [string]$Publisher,

        [switch]$BuiltInOnly,

        [switch]$PartnerBuiltOnly,

        [switch]$PreviewOnly,

        [string]$TenantId
    )

    $route = Get-PurviewRegisteredRoute -Name 'GetPurviewDataConnectorCatalog'
    $headers = Get-PurviewPageHeader -Page 'DataConnector' -TenantId $TenantId -Ingestion
    $requestPath = '{0}?correlationId={1}&locale=en-us' -f ([string]$route.path), [uri]::EscapeDataString(([guid]::NewGuid()).Guid)
    $response = Invoke-PurviewProxyRequest -Path $requestPath -Method ([string]$route.method) -Headers $headers -TenantId $TenantId

    if ($response -and $response.PSObject.Properties['ErrorMessage'] -and -not [string]::IsNullOrWhiteSpace([string]$response.ErrorMessage)) {
        throw "Purview data connector catalog returned an error. $($response.ErrorMessage)"
    }

    $connectors = if ($response -and $response.PSObject.Properties['Results']) {
        @($response.Results)
    }
    else {
        @()
    }

    $output = foreach ($connector in $connectors) {
        $supportedGeographies = @(
            [string]$connector.SupportedGeographies -split ';' |
                ForEach-Object { $_.Trim() } |
                Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
        )

        [pscustomobject][ordered]@{
            Id                             = $connector.Name
            DisplayName                    = $connector.DisplayName
            ContentSourceApplication       = $connector.ContentSourceApplication
            ConnectorCategory              = $connector.ConnectorCategory
            Category                       = $connector.Category
            Publisher                      = $connector.Publisher
            IsBuiltIn                      = $true -eq (ConvertFrom-PurviewBooleanValue $connector.IsBuiltIn)
            IsInPreview                    = $true -eq (ConvertFrom-PurviewBooleanValue $connector.IsInPreview)
            IsPartnerBuilt                 = $true -eq (ConvertFrom-PurviewBooleanValue $connector.IsPartnerBuilt)
            IsJobCreationDisabled          = $true -eq (ConvertFrom-PurviewBooleanValue $connector.IsJobCreationDisabled)
            DefaultAutomaticMappingStatus  = $true -eq (ConvertFrom-PurviewBooleanValue $connector.DefaultAutomaticMappingStatus)
            AutomaticMappingProperty       = $connector.AutomaticMappingProperty
            CustomUserMappingProperty      = $connector.CustomUserMappingProperty
            DocumentationLink              = $connector.DocumentationLink
            ConnectorUrl                   = $connector.ConnectorUrl
            SignInLink                     = $connector.SignInLink
            SupportLink                    = $connector.SupportLink
            ItemClass                      = $connector.ItemClass
            SupportedGeographies           = $supportedGeographies
            Raw                            = $connector
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.DisplayName -like $Name })
    }

    if (-not [string]::IsNullOrWhiteSpace($Category)) {
        $output = @($output | Where-Object { $_.Category -like $Category })
    }

    if (-not [string]::IsNullOrWhiteSpace($ConnectorCategory)) {
        $output = @($output | Where-Object { $_.ConnectorCategory -like $ConnectorCategory })
    }

    if (-not [string]::IsNullOrWhiteSpace($Publisher)) {
        $output = @($output | Where-Object { $_.Publisher -like $Publisher })
    }

    if ($BuiltInOnly) {
        $output = @($output | Where-Object IsBuiltIn)
    }

    if ($PartnerBuiltOnly) {
        $output = @($output | Where-Object IsPartnerBuilt)
    }

    if ($PreviewOnly) {
        $output = @($output | Where-Object IsInPreview)
    }

    return @($output)
}
