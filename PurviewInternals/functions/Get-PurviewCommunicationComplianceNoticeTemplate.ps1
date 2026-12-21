function Get-PurviewCommunicationComplianceNoticeTemplate {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'CommunicationCompliance' -TenantId $TenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetCommunicationComplianceNoticeTemplate' -Headers $headers -TenantId $TenantId
    $templates = if ($response -and $response.PSObject.Properties['value']) {
        @($response.value)
    }
    else {
        @($response)
    }

    $output = foreach ($template in $templates) {
        [pscustomobject][ordered]@{
            Id                   = [string]$template.Id
            Name                 = [string]$template.Name
            DisplayName          = [string]$template.DisplayName
            Description          = [string]$template.Description
            SecondaryKey         = [string]$template.SecondaryKey
            CreatedDateTime      = if ([string]::IsNullOrWhiteSpace([string]$template.CreatedDateTime)) { $null } else { [datetime]$template.CreatedDateTime }
            LastModifiedDateTime = if ([string]::IsNullOrWhiteSpace([string]$template.LastModifiedDateTime)) { $null } else { [datetime]$template.LastModifiedDateTime }
            Raw                  = $template
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.Name -like $Name -or $_.DisplayName -like $Name })
    }

    return @($output)
}
