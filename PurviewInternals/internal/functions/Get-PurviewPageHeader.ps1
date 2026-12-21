$purviewPageHeaderProfiles = & {
    $informationBarrierClientPages = [System.Collections.Generic.Dictionary[string, string]]::new()
    $informationBarrierClientPages['/informationbarrier/overview'] = 'informationbarrieroverviewpurview@mip'
    $informationBarrierClientPages['/informationbarrier/segments'] = 'informationbarriersegmentspurview@mip'
    $informationBarrierClientPages['/informationbarrier/policies'] = 'informationbarrierpoliciespurview@mip'
    $informationBarrierClientPages['/informationbarrier/applications'] = 'informationbarrierapplicationspurview@mip'

    $pageProfiles = @{
        AdaptiveScope = @{
            SupportedParameters = @('WebSession')
            RefererPath = '/settings/adaptivescope'
            ClientPage = 'adaptivescope@permission'
            TenantQuerySeparator = '?'
        }
        AdministrativeUnit = @{
            SupportedParameters = @('WebSession')
            RefererPath = '/settings/administrativeUnit'
            ClientPage = 'administrativeUnit@permission'
            TenantQuerySeparator = '?'
        }
        Audit = @{
            SupportedParameters = @('WebSession', 'IncludeAcceptedStatusCode')
            RefererPath = '/audit/auditsearch'
            ClientPage = 'auditsearch@auditlogsearch'
            TenantQuerySeparator = '?'
            AcceptedStatusCode = '3..|4..|50.'
        }
        CommunicationCompliance = @{
            SupportedParameters = @('WebSession')
            RefererPath = '/settings/application-settings/cc'
            ClientPage = 'settings_appview@scc-runtime'
            TenantQuerySeparator = '?'
            AnchorMailbox = 'APP:SupervisionPolicy@{0}'
        }
        ComplianceAlerts = @{
            SupportedParameters = @('WebSession')
            RefererPath = '/compliancealerts/compliancealerts'
            ClientPage = 'compliancealerts@scc'
            TenantQuerySeparator = '?'
        }
        ContentExplorer = @{
            SupportedParameters = @()
            RefererPath = '/informationprotection/dataclassification/contentexplorer'
            ClientPage = 'dataclassificationcontentexplorer@mip'
            UseSessionPackageVersion = $true
            RequiresTenantId = $true
            TenantQuerySeparator = '?'
        }
        DataConnector = @{
            SupportedParameters = @('WebSession', 'Ingestion')
            RefererPath = '/settings/dataconnector_allconnectors'
            ClientPage = 'dataconnector_allconnectors@datagovernance'
            IngestionServiceType = 'Ingestion'
        }
        DataConnectorStatus = @{
            SupportedParameters = @('WebSession')
            RefererPath = '/settings/dataconnector_myconnectors'
            ClientPage = 'dataconnector_myconnectors@datagovernance'
            ServiceType = 'Ingestion'
        }
        DeviceDiagnostics = @{
            SupportedParameters = @('WebSession')
            RefererPath = '/settings/application-settings/datalossprevention?settingid=DeviceDiagnosticsSettings'
            ClientPage = 'settings_appview@scc-runtime'
            TenantQuerySeparator = '&'
        }
        DeviceHealth = @{
            SupportedParameters = @('WebSession')
            RefererPath = '/settings/reportdeviceshealth'
            ClientPage = 'reportdeviceshealth@mip'
        }
        DevicePackage = @{
            SupportedParameters = @('WebSession', 'PackageType')
            RefererPath = '/settings/deviceonboarding'
            ClientPage = 'Onboarding@wicd-cloud'
            OffboardingRefererPath = '/settings/deviceoffboarding'
            OffboardingClientPage = 'Offboarding@wicd-cloud'
            ClientPackageVersion = '20260515.1'
        }
        Device = @{
            SupportedParameters = @('WebSession')
            RefererPath = '/settings/devices'
            ClientPage = 'Devices@wicd-cloud'
            ClientPackageVersion = '20260515.1'
        }
        Dsi = @{
            SupportedParameters = @('WebSession')
            RefererPath = '/dsi/overviewpage'
            ClientPage = 'dsiOverview@dsi'
            TenantQuerySeparator = '?'
        }
        EndpointDlp = @{
            SupportedParameters = @('WebSession', 'ForAdminCommand')
            RefererPath = '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings'
            ClientPage = 'settings_appview@scc-runtime'
            TenantQuerySeparator = '&'
            AdminServiceType = 'Ucc'
        }
        EntraRole = @{
            SupportedParameters = @('WebSession')
            RefererPath = '/settings/purviewaadpermissions'
            ClientPage = 'purviewaadpermissions@scc'
            TenantQuerySeparator = '?'
        }
        FileQuarantine = @{
            SupportedParameters = @('WebSession')
            RefererPath = '/settings/application-settings/datalossprevention?settingid=FileQuarantine'
            ClientPage = 'settings_appview@scc-runtime'
            TenantQuerySeparator = '&'
        }
        Home = @{
            SupportedParameters = @('WebSession', 'Accept', 'IncludeAcceptedStatusCode')
            RefererPath = '/home'
            ClientPage = 'home@purview-platformexperience'
            TenantQuerySeparator = '?'
            AcceptedStatusCode = '3..|4..|50.'
            OverrideAccept = $true
        }
        InformationBarrier = @{
            SupportedParameters = @('WebSession', 'RefererPath')
            ClientPages = [System.Collections.ObjectModel.ReadOnlyDictionary[string, string]]::new($informationBarrierClientPages)
        }
        InsiderRisk = @{
            SupportedParameters = @('WebSession')
            RefererPath = '/settings/application-settings/insiderriskmgmt'
            ClientPage = 'settings_appview@scc-runtime'
            AedServiceCaller = 'InsiderRisk'
            ClientFlights = 'EnableAPDLPEnforceMode,EnableUseOfEntityForIrmCaseUpdate,EnableCWBSendEmailMigrationForIrm,EnableAdminUnitsForPolicy'
        }
        JustInTimeProtection = @{
            SupportedParameters = @('WebSession', 'ForAdminCommand')
            RefererPath = '/settings/application-settings/datalossprevention?settingid=JustInTimeProtectionSettings'
            ClientPage = 'settings_appview@scc-runtime'
            TenantQuerySeparator = '&'
            AdminServiceType = 'Ucc'
        }
        LicenseUsage = @{
            SupportedParameters = @('WebSession')
            RefererPath = '/payAsYouGo/cbill/LicenseUsage'
            ClientPage = 'licenseUsage@cbill'
            TenantQuerySeparator = '?'
        }
        Ocr = @{
            SupportedParameters = @('WebSession')
            RefererPath = '/settings/opticalcharacterrecognition'
            ClientPage = 'opticalcharacterrecognition@mip'
        }
        Permissions = @{
            SupportedParameters = @('WebSession')
            RefererPath = '/settings/purviewpermissions'
            ClientPage = 'purviewpermissions@permission'
            TenantQuerySeparator = '?'
        }
    }
    $profiles = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($pageName in $pageProfiles.Keys) {
        $pageProfile = [System.Collections.Generic.Dictionary[string, object]]::new()
        foreach ($entry in $pageProfiles[$pageName].GetEnumerator()) {
            $pageProfile.Add($entry.Key, $entry.Value)
        }
        $pageProfile['SupportedParameters'] = [array]::AsReadOnly([string[]]$pageProfile['SupportedParameters'])
        $profiles.Add($pageName, [System.Collections.ObjectModel.ReadOnlyDictionary[string, object]]::new($pageProfile))
    }

    [System.Collections.ObjectModel.ReadOnlyDictionary[string, object]]::new($profiles)
}

function Get-PurviewPageHeader {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet(
            'AdaptiveScope', 'AdministrativeUnit', 'Audit', 'CommunicationCompliance', 'ComplianceAlerts',
            'ContentExplorer', 'DataConnector', 'DataConnectorStatus', 'DeviceDiagnostics', 'DeviceHealth',
            'DevicePackage', 'Device', 'Dsi', 'EndpointDlp', 'EntraRole',
            'FileQuarantine', 'Home', 'InformationBarrier', 'InsiderRisk', 'JustInTimeProtection',
            'LicenseUsage', 'Ocr', 'Permissions'
        )]
        [string]$Page,

        [string]$TenantId,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [switch]$ForAdminCommand,

        [switch]$IncludeAcceptedStatusCode,

        [switch]$Ingestion,

        [string]$Accept = 'application/json, text/plain, */*',

        [ValidateSet('Onboarding', 'Offboarding')]
        [string]$PackageType = 'Onboarding',

        [string]$RefererPath
    )

    $pageProfile = $null
    if (-not $purviewPageHeaderProfiles.TryGetValue($Page, [ref]$pageProfile)) {
        throw "Invalid Purview page '$Page'."
    }

    $supportedParameters = $pageProfile['SupportedParameters']
    $sharedParameters = @('Page', 'TenantId') + [System.Management.Automation.PSCmdlet]::CommonParameters
    foreach ($parameterName in $PSBoundParameters.Keys) {
        if ($parameterName -notin $sharedParameters -and $parameterName -notin $supportedParameters) {
            throw "Parameter '-$parameterName' is not supported for Purview page '$Page'."
        }
    }

    $request = @{
        TenantId = $TenantId
        RefererPath = $pageProfile['RefererPath']
        ClientPage = $pageProfile['ClientPage']
    }

    if ('WebSession' -in $supportedParameters) {
        $request.WebSession = $WebSession
    }

    if (-not $pageProfile['UseSessionPackageVersion']) {
        $request.ClientPackageVersion = if ($pageProfile['ClientPackageVersion']) { $pageProfile['ClientPackageVersion'] } else { '1.1.722.14' }
    }

    if ($pageProfile['ClientPages']) {
        if ([string]::IsNullOrEmpty($RefererPath)) {
            throw 'RefererPath is required for Information Barriers.'
        }

        $clientPage = $pageProfile['ClientPages'][$RefererPath.ToLowerInvariant()]
        if (-not $clientPage) {
            throw "Unsupported Information Barriers referer path: $RefererPath"
        }

        $request.RefererPath = $RefererPath
        $request.ClientPage = $clientPage
    }
    elseif ($pageProfile['OffboardingRefererPath'] -and $PackageType -eq 'Offboarding') {
        $request.RefererPath = $pageProfile['OffboardingRefererPath']
        $request.ClientPage = $pageProfile['OffboardingClientPage']
    }

    if ($pageProfile['RequiresTenantId'] -and [string]::IsNullOrEmpty($TenantId)) {
        throw "TenantId is required for $Page."
    }

    if ($pageProfile['TenantQuerySeparator']) {
        if (-not $pageProfile['RequiresTenantId']) {
            $request.TenantId = Resolve-PurviewSessionTenantId -WebSession $WebSession -TenantId $TenantId
        }

        if ($pageProfile['RequiresTenantId'] -or -not [string]::IsNullOrWhiteSpace($request.TenantId)) {
            $request.RefererPath = '{0}{1}tid={2}' -f $request.RefererPath, $pageProfile['TenantQuerySeparator'], [uri]::EscapeDataString($request.TenantId)
        }
    }

    $headers = Get-PurviewPortalRequestHeader @request
    if ($pageProfile['OverrideAccept']) {
        $headers.Accept = $Accept
    }
    if ($IncludeAcceptedStatusCode -and $pageProfile['AcceptedStatusCode']) {
        $headers['x-accepted-statuscode'] = $pageProfile['AcceptedStatusCode']
    }
    if ($pageProfile['ServiceType']) {
        $headers['x-servicetype'] = $pageProfile['ServiceType']
    }
    elseif ($ForAdminCommand -and $pageProfile['AdminServiceType']) {
        $headers['x-servicetype'] = $pageProfile['AdminServiceType']
    }
    elseif ($Ingestion -and $pageProfile['IngestionServiceType']) {
        $headers['x-servicetype'] = $pageProfile['IngestionServiceType']
    }
    if ($pageProfile['AnchorMailbox'] -and -not [string]::IsNullOrWhiteSpace($request.TenantId)) {
        $headers['x-anchormailbox'] = $pageProfile['AnchorMailbox'] -f $request.TenantId
    }
    if ($pageProfile['AedServiceCaller']) {
        $headers['x-aedservice-caller'] = $pageProfile['AedServiceCaller']
        $headers['x-client-flights'] = $pageProfile['ClientFlights']
    }

    return $headers
}
