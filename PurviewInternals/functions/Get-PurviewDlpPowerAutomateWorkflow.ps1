function Get-PurviewDlpPowerAutomateWorkflow {
    <#
    .SYNOPSIS
    Gets DLP Power Automate workflows from Purview.

    .EXAMPLE
    Get-PurviewDlpPowerAutomateWorkflow -Name 'Escalate to compliance'

    Returns matching DLP Power Automate workflows for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$TenantId
    )

    $headers = Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath '/settings/application-settings/datalossprevention?settingid=PowerAutomate' -ClientPage 'settings_appview@scc-runtime' -ClientPackageVersion '1.1.722.14'
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewDlpPowerAutomateWorkflow' -Headers $headers -TenantId $TenantId
    $workflows = if ($response -and $response.PSObject.Properties.Name -contains 'value') {
        @($response.value)
    }
    else {
        @($response)
    }

    $output = foreach ($workflow in $workflows) {
        $properties = if ($workflow.PSObject.Properties.Name -contains 'properties') {
            ConvertFrom-PurviewJsonValue -Value $workflow.properties
        }
        else {
            $null
        }

        $definitionSummary = if ($null -ne $properties -and $properties.PSObject.Properties.Name -contains 'definitionSummary') {
            $properties.definitionSummary
        }
        else {
            $null
        }

        $matchingTrigger = @($definitionSummary.triggers | Where-Object {
            $null -ne $_ -and
            $_.PSObject.Properties.Name -contains 'api' -and
            $null -ne $_.api -and
            $_.api.PSObject.Properties.Name -contains 'name' -and
            [string]$_.api.name -eq 'shared_microsoft365compliance' -and
            $_.PSObject.Properties.Name -contains 'operationId' -and
            [string]$_.operationId -eq 'OnDlpRuleMatch'
        })[0]

        $displayName = if ($null -ne $properties -and $properties.PSObject.Properties.Name -contains 'displayName') {
            [string]$properties.displayName
        }
        else {
            $null
        }

        $environmentName = if ($workflow.PSObject.Properties.Name -contains 'id' -and [string]$workflow.id -match '/environments/([^/]+)/') {
            $Matches[1]
        }
        else {
            '~default'
        }

        [pscustomobject][ordered]@{
            Name               = [string]$workflow.name
            DisplayName        = $displayName
            EnvironmentName    = $environmentName
            State              = if ($null -ne $properties -and $properties.PSObject.Properties.Name -contains 'state') { [string]$properties.state } else { $null }
            ProvisioningMethod = if ($null -ne $properties -and $properties.PSObject.Properties.Name -contains 'provisioningMethod') { [string]$properties.provisioningMethod } else { $null }
            CreatedTime        = ConvertFrom-PurviewDateTimeValue $properties.createdTime
            LastModifiedTime   = ConvertFrom-PurviewDateTimeValue $properties.lastModifiedTime
            TriggerApiName     = if ($null -ne $matchingTrigger) { [string]$matchingTrigger.api.name } else { $null }
            TriggerOperationId = if ($null -ne $matchingTrigger) { [string]$matchingTrigger.operationId } else { $null }
            Raw                = $workflow
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.Name -like $Name -or $_.DisplayName -like $Name })
    }

    return @($output)
}
