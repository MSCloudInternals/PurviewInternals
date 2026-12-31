function Get-PurviewEDiscoveryCase {
    <#
    .SYNOPSIS
    Lists or filters the eDiscovery cases returned by Purview.

    .DESCRIPTION
    Reads the existing eDiscovery case list once. Filters apply locally to
    the returned records. The command preserves the case fields and order.
    A failed request, malformed list, continuation link or inconsistent
    OData count stops the command before filtering. No next link is followed.

    .PARAMETER Name
    Matches the display name using a PowerShell wildcard pattern.

    .PARAMETER Status
    Matches the returned lifecycle status exactly, ignoring case.

    .PARAMETER Id
    Matches the returned case ID exactly, ignoring case.

    .EXAMPLE
    Get-PurviewEDiscoveryCase -Name 'Matter*' -Status Active |
        Select-Object id, displayName, status, caseType
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId,

        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [ValidateNotNullOrEmpty()]
        [string]$Status,

        [ValidateNotNullOrEmpty()]
        [string]$Id
    )

    $response = @()
    $invalidResponse = $false
    try {
        $headers = Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath '/settings/application-settings/ediscovery' -ClientPage '/settings/application-settings/ediscovery' -ErrorAction Stop
        $response = @(Invoke-PurviewRegisteredRoute -Name 'GetEDiscoveryCase' -RequireHttp200 -ValidateJsonMemberNames -PreserveJsonNames -Headers $headers -TenantId $TenantId -ErrorAction Stop)
    }
    catch {
        $errorId = ($_.FullyQualifiedErrorId -split ',', 2)[0]
        if ($_.Exception -is [OperationCanceledException] -and
            $errorId -cin @('PurviewPortalDisconnected', 'PurviewPortalConnectionChanged')) {
            $ErrorActionPreference = 'Stop'
            throw $_
        }

        $invalidResponse = $true
    }

    # An empty bare JSON collection can produce zero pipeline items.
    $cases = $response
    $collectionProperty = $null
    if ($response.Count -eq 1 -and $response[0] -is [array]) {
        $cases = $response[0]
    }
    elseif ($response.Count -eq 1 -and $response[0] -is [System.Management.Automation.PSCustomObject]) {
        $body = $response[0]
        $httpStatus = [System.Net.HttpStatusCode]::OK
        $failedStatus = [Enum]::TryParse([System.Net.HttpStatusCode], [string]$body.StatusCode, $true, [ref]$httpStatus) -and
            [int]$httpStatus -ge 400 -and [int]$httpStatus -lt 600
        $collectionProperty = $body.PSObject.Properties['value']
        if ($collectionProperty) {
            $cases = $collectionProperty.Value
            $next = $body.'@odata.nextLink'
            $total = $body.PSObject.Properties['@odata.count']
            $invalidResponse = ($null -ne $next -and ($next -isnot [string] -or -not [string]::IsNullOrEmpty($next))) -or
                ($total -and (($total.Value -isnot [int] -and $total.Value -isnot [long]) -or $total.Value -ne $cases.Count))
        }
        $invalidResponse = $invalidResponse -or $failedStatus -or $null -ne $body.error -or $cases -isnot [array]
    }

    if (-not $invalidResponse) {
        $caseFields = @(
            'id', 'displayName', 'description', 'createdBy', 'createdDateTime', 'lastModifiedBy',
            'lastModifiedDateTime', 'status', 'caseType', 'closedBy', 'closedDateTime',
            'externalId', 'isPrioritized', 'loadSetsCount', 'isExodiaEnabled'
        )
        foreach ($case in $cases) {
            if ($case -isnot [System.Management.Automation.PSCustomObject] -or $null -ne $case.error -or
                $case.PSObject.Properties['value'] -or $case.PSObject.Properties['@odata.context'] -or
                $case.PSObject.Properties['@odata.count'] -or $case.PSObject.Properties['@odata.nextLink']) {
                $invalidResponse = $true
                break
            }

            # A bare record can contain any documented case field, including one with a null value.
            if (-not $collectionProperty -and -not ($case.PSObject.Properties.Name |
                    Where-Object { $_ -in $caseFields } | Select-Object -First 1)) {
                $invalidResponse = $true
                break
            }
        }
    }

    if ($invalidResponse) {
        $ErrorActionPreference = 'Stop'
        throw [System.Management.Automation.ErrorRecord]::new(
            [InvalidOperationException]::new('Purview did not return a usable eDiscovery case list. Check the Purview connection and the case list in the portal, then retry.'),
            'PurviewEDiscoveryCaseUnavailable', 'InvalidResult', $null
        )
    }

    if ($PSBoundParameters.ContainsKey('Name')) {
        $cases = @($cases | Where-Object {
            $_.displayName -is [string] -and -not [string]::IsNullOrWhiteSpace($_.displayName) -and $_.displayName -like $Name
        })
    }
    if ($PSBoundParameters.ContainsKey('Status')) {
        $cases = @($cases | Where-Object {
            $_.status -is [string] -and -not [string]::IsNullOrWhiteSpace($_.status) -and
                [string]::Equals($_.status, $Status, [StringComparison]::OrdinalIgnoreCase)
        })
    }
    if ($PSBoundParameters.ContainsKey('Id')) {
        $cases = @($cases | Where-Object {
            $_.id -is [string] -and -not [string]::IsNullOrWhiteSpace($_.id) -and
                [string]::Equals($_.id, $Id, [StringComparison]::OrdinalIgnoreCase)
        })
    }

    return $cases
}
