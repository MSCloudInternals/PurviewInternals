function Get-PurviewCommunicationComplianceNoticeTemplate {
    <#
    .SYNOPSIS
    Gets Communication Compliance notice templates from Purview.

    .EXAMPLE
    Get-PurviewCommunicationComplianceNoticeTemplate -Name 'Missing disclosure'

    Returns matching Communication Compliance notice templates for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'CommunicationCompliance' -TenantId $TenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetCommunicationComplianceNoticeTemplate' -Headers $headers -TenantId $TenantId -PreserveJsonArray
    Assert-PurviewCommunicationResponse -Response $response -Collection
    $templates = if ($response -is [array]) { $response } else { $response.value }

    $output = foreach ($template in $templates) {
        [pscustomobject][ordered]@{
            Id                   = [string]$template.Id
            Name                 = [string]$template.Name
            DisplayName          = [string]$template.DisplayName
            Description          = [string]$template.Description
            SecondaryKey         = [string]$template.SecondaryKey
            CreatedDateTime      = ConvertFrom-PurviewDateTimeValue $template.CreatedDateTime
            LastModifiedDateTime = ConvertFrom-PurviewDateTimeValue $template.LastModifiedDateTime
            Raw                  = $template
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.Name -like $Name -or $_.DisplayName -like $Name })
    }

    return @($output)
}
