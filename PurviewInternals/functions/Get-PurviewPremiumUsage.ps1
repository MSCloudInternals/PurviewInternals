function Get-PurviewPremiumUsage {
    <#
    .SYNOPSIS
    Gets premium usage from Purview.

    .EXAMPLE
    Get-PurviewPremiumUsage | Select-Object ReportingDate, ComplianceState

    Shows the reporting date and compliance state for premium usage.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [datetime]$AsOf = [datetime]::UtcNow.Date,

        [string]$TenantId
    )

    $asOfUtc = if ($AsOf.Kind -eq [DateTimeKind]::Unspecified) {
        [datetime]::SpecifyKind($AsOf, [DateTimeKind]::Utc)
    }
    else {
        $AsOf.ToUniversalTime()
    }

    $reportDate = $asOfUtc.ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [System.Globalization.CultureInfo]::InvariantCulture)
    $encodedReportDate = [uri]::EscapeDataString($reportDate)
    $headers = Get-PurviewPageHeader -Page 'LicenseUsage' -TenantId $TenantId

    $tenantUsage = Invoke-PurviewPageRequest -Method Get -Path "/apiproxy/cbill/LicenseUsage/E5TenantUsage?date=$encodedReportDate" -Headers $headers
    $solutionBreakdown = Invoke-PurviewPageRequest -Method Get -Path "/apiproxy/cbill/LicenseUsage/E5TenantSolutionBreakdown?date=$encodedReportDate" -Headers $headers
    $licenseBreakdown = Invoke-PurviewPageRequest -Method Get -Path "/apiproxy/cbill/LicenseUsage/E5TenantLicenseBreakdown?date=$encodedReportDate" -Headers $headers

    $solutionRecords = @($solutionBreakdown.solutionBreakdowns | Sort-Object overUsageCount -Descending)
    $licenseRecords = @($licenseBreakdown.licenseTypeBreakdowns | Sort-Object totalLicenses -Descending)

    return [pscustomobject]@{
        ReportingDate        = if ($tenantUsage.reportingDate) { $tenantUsage.reportingDate } else { $solutionBreakdown.reportingDate }
        ComplianceState      = if ($tenantUsage.complianceState) { $tenantUsage.complianceState } else { $solutionBreakdown.complianceState }
        LicenseSummary       = $tenantUsage.licenseSummary
        SolutionBreakdowns   = $solutionRecords
        LicenseTypeBreakdowns = $licenseRecords
        OverUsageSolutions   = @($solutionRecords | Where-Object overUsageCount -gt 0)
        Raw                  = [pscustomobject]@{
            TenantUsage       = $tenantUsage
            SolutionBreakdown = $solutionBreakdown
            LicenseBreakdown  = $licenseBreakdown
            RequestedAsOf     = $reportDate
        }
    }
}
