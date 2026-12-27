function Get-PurviewServiceAnnouncementMessage {
    <#
    .SYNOPSIS
    Gets service announcement messages from Purview.

    .EXAMPLE
    Get-PurviewServiceAnnouncementMessage -Top 25 -MaxPages 2

    Requests up to two pages of service announcements.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateRange(1, 100)]
        [int]$Top = 50,

        [ValidateRange(1, 20)]
        [int]$MaxPages = 1,

        [string]$Category,

        [string]$Service,

        [switch]$MajorChangeOnly,

        [string]$TenantId,

        [switch]$Raw
    )

    $headers = Get-PurviewPageHeader -Page 'Home' -TenantId $TenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewServiceAnnouncementMessage' -Headers $headers -TenantId $TenantId -PlaceholderValues @{ Top = $Top } -PreserveJsonArray
    $paging = @{
        Collection     = 'admin/serviceAnnouncement/messages'
        Headers        = $headers
        TenantId       = $TenantId
        FirstPageQuery = '?$top=' + $Top
        MaxPages       = $MaxPages
    }
    $messages = Resolve-PurviewGraphCollection -Response $response @paging
    foreach ($message in $messages) {
        if ($Category -and $message.category -notlike $Category) { continue }
        $services = @($message.services ?? @())
        if ($Service -and -not ($services -like $Service)) { continue }
        $isMajorChange = ConvertFrom-PurviewBooleanValue $message.isMajorChange
        if ($MajorChangeOnly -and -not ($true -eq $isMajorChange)) { continue }
        if ($Raw) {
            $message
            continue
        }

        [pscustomobject][ordered]@{
            Id                       = $message.id
            Title                    = $message.title
            Category                 = $message.category
            Severity                 = $message.severity
            Services                 = $services
            IsMajorChange            = $isMajorChange
            StartDateTime            = ConvertFrom-PurviewDateTimeValue $message.startDateTime
            LastModifiedDateTime     = ConvertFrom-PurviewDateTimeValue $message.lastModifiedDateTime
            EndDateTime              = ConvertFrom-PurviewDateTimeValue $message.endDateTime
            ActionRequiredByDateTime = ConvertFrom-PurviewDateTimeValue $message.actionRequiredByDateTime
            Raw                      = $message
        }
    }
}
