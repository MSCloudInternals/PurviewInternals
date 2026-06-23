function Get-PurviewSpoPolicyHeader {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string]$TenantId,

        [string]$RefererPath = '/settings/application-settings/recordsmanagement',

        [string]$ClientPage = 'settings_appview@scc-runtime',

        [string]$RequestContext = 'appId=cid-v1:24b64180-172a-4f78-a057-708a336e0df1',

        [string]$ClientPackageVersion,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession
    )

    return Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath $RefererPath -ClientPage $ClientPage -RequestContext $RequestContext -ClientPackageVersion $ClientPackageVersion -WebSession $WebSession
}
