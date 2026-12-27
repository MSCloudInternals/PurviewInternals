function Get-PurviewDlpEmailTemplate {
    <#
    .SYNOPSIS
    Gets DLP email templates from Purview.

    .EXAMPLE
    Get-PurviewDlpEmailTemplate -Name 'Policy reminder'

    Returns matching DLP email templates for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$TenantId
    )

    $headers = Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath '/settings/application-settings/datalossprevention?settingid=EmailTemplates' -ClientPage 'settings_appview@scc-runtime' -ClientPackageVersion '1.1.722.14'
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewDlpEmailTemplate' -Headers $headers -TenantId $TenantId
    $templates = @(${response}?.ResultData | Where-Object { $null -ne $_ })

    $output = foreach ($template in $templates) {
        $templateName = if ($template.PSObject.Properties.Name -contains 'Name') {
            [string]$template.Name
        }
        elseif ($template.PSObject.Properties.Name -contains 'TemplateName') {
            [string]$template.TemplateName
        }
        else {
            $null
        }

        $displayName = if ($template.PSObject.Properties.Name -contains 'DisplayName') {
            [string]$template.DisplayName
        }
        elseif ($template.PSObject.Properties.Name -contains 'Title') {
            [string]$template.Title
        }
        else {
            $templateName
        }

        [pscustomobject][ordered]@{
            TemplateId  = if ($template.PSObject.Properties.Name -contains 'TemplateId') { [string]$template.TemplateId } elseif ($template.PSObject.Properties.Name -contains 'Id') { [string]$template.Id } else { $null }
            Name        = $templateName
            DisplayName = $displayName
            Subject     = if ($template.PSObject.Properties.Name -contains 'Subject') { [string]$template.Subject } elseif ($template.PSObject.Properties.Name -contains 'EmailSubject') { [string]$template.EmailSubject } else { $null }
            Locale      = if ($template.PSObject.Properties.Name -contains 'Locale') { [string]$template.Locale } elseif ($template.PSObject.Properties.Name -contains 'Language') { [string]$template.Language } else { $null }
            Description = if ($template.PSObject.Properties.Name -contains 'Description') { [string]$template.Description } else { $null }
            Raw         = $template
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.Name -like $Name -or $_.DisplayName -like $Name })
    }

    return @($output)
}
