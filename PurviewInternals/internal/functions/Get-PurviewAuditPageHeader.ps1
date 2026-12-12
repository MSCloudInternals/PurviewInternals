function Get-PurviewAuditPageHeader {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string]$TenantId,

        [switch]$IncludeAcceptedStatusCode,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession
    )

    $resolvedTenantId = Resolve-PurviewSessionTenantId -WebSession $WebSession -TenantId $TenantId

    $refererPath = '/audit/auditsearch'
    if (-not [string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        $refererPath = '/audit/auditsearch?tid={0}' -f [uri]::EscapeDataString($resolvedTenantId)
    }

    $headers = Get-PurviewPortalRequestHeader -TenantId $resolvedTenantId -RefererPath $refererPath -ClientPage 'auditsearch@auditlogsearch' -ClientPackageVersion '1.1.722.14' -WebSession $WebSession
    if ($IncludeAcceptedStatusCode) {
        $headers['x-accepted-statuscode'] = '3..|4..|50.'
    }

    return $headers
}
