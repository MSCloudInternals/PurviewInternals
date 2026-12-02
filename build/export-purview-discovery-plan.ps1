param(
    [Parameter()]
    [AllowEmptyCollection()]
    [string[]]$PlanIds,

    [Parameter()]
    [string]$TenantId,

    [Parameter()]
    [string]$ClientVersion = '1.0.2774.1',

    [Parameter()]
    [string]$DiscoveryPlanPath = (Join-Path (Join-Path $PSScriptRoot '..\TestResults') 'Artifacts\purview-discovery-plan.json'),

    [Parameter()]
    [string]$CapturePlanPath = (Join-Path (Join-Path $PSScriptRoot '..\TestResults') 'Artifacts\purview-browser-capture-plan.json')
)

. (Join-Path $PSScriptRoot 'PurviewSurfaceRegistry.ps1')

$PlanIds = ConvertTo-PurviewCapturePlanIds -PlanIds $PlanIds

$repositoryRoot = Resolve-Path (Join-Path $PSScriptRoot '..')
$discoveryPlan = Export-PurviewDiscoveryPlan -OutputPath $DiscoveryPlanPath -RepositoryRoot $repositoryRoot -PlanIds $PlanIds -TenantId $TenantId
$capturePlan = Export-PurviewBrowserCapturePlan -OutputPath $CapturePlanPath -RepositoryRoot $repositoryRoot -PlanIds $PlanIds -TenantId $TenantId -ClientVersion $ClientVersion

[pscustomobject]@{
    DiscoveryPlanPath = $DiscoveryPlanPath
    CapturePlanPath   = $CapturePlanPath
    DiscoveryPlan     = $discoveryPlan
    CapturePlan       = $capturePlan
}
