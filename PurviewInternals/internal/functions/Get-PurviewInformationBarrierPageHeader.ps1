function Get-PurviewInformationBarrierPageHeader {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string]$TenantId,

        [Parameter(Mandatory)]
        [string]$RefererPath,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession
    )

    $clientPage = switch ($RefererPath.ToLowerInvariant()) {
        '/informationbarrier/overview' {
            'informationbarrieroverviewpurview@mip'
            break
        }
        '/informationbarrier/segments' {
            'informationbarriersegmentspurview@mip'
            break
        }
        '/informationbarrier/policies' {
            'informationbarrierpoliciespurview@mip'
            break
        }
        '/informationbarrier/applications' {
            'informationbarrierapplicationspurview@mip'
            break
        }
        default {
            throw "Unsupported Information Barriers referer path: $RefererPath"
        }
    }

    return Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath $RefererPath -ClientPage $clientPage -ClientPackageVersion '1.1.722.14' -WebSession $WebSession
}
