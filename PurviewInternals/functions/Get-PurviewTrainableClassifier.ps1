function Get-PurviewTrainableClassifier {
    <#
    .SYNOPSIS
    Gets trainable classifiers from Purview.

    .EXAMPLE
    Get-PurviewTrainableClassifier -Name 'Invoices'

    Returns matching trainable classifiers for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [switch]$Detailed,

        [string]$TenantId
    )

    $headers = Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath '/datalifecyclemanagement/dataclassification/trainableclassifiers' -ClientPage 'dataclassificationtrainableclassifiers@mip'
    $metadataRecords = @(Invoke-PurviewRegisteredRoute -Name 'GetTrainableClassifierMetadata' -Headers $headers -TenantId $TenantId)
    $detailById = @{}

    if ($Detailed) {
        foreach ($record in @(Invoke-PurviewRegisteredRoute -Name 'GetTrainableClassifierModel' -Headers $headers -TenantId $TenantId)) {
            $recordId = [string]($record.CategoryId ?? $record.ModelId ?? $record.Id)
            if (-not [string]::IsNullOrWhiteSpace($recordId)) {
                $detailById[$recordId] = $record
            }
        }
    }

    $output = foreach ($record in $metadataRecords) {
        $recordId = [string]$record.id
        $detail = if ($detailById.ContainsKey($recordId)) { $detailById[$recordId] } else { $null }
        $item = [ordered]@{
            Id               = $recordId
            Name             = $record.name
            Type             = $record.type
            SubType          = $record.subType
            BusinessFunction = $record.businessFunction
            Applications     = $record.applications
            AllowedLanguages = @($record.allowedLanguages)
            IsDeprecated     = $true -eq (ConvertFrom-PurviewBooleanValue $record.isDeprecated)
        }

        if ($Detailed) {
            $item['DisplayName'] = if ($detail -and $detail.DisplayName) { $detail.DisplayName } else { $record.name }
            $item['IsPublished'] = $true -eq (ConvertFrom-PurviewBooleanValue $detail.IsPublished)
            $item['IsMicrosoftProvided'] = if ($null -ne $detail) { $true -eq (ConvertFrom-PurviewBooleanValue $detail.IsOOB) } else { $record.type -eq 'GlobalOOB' }
            $item['ModelStatus'] = if ($detail) { $detail.ModelStatus } else { $null }
            $item['JobProcessedStatus'] = if ($detail) { $detail.JobProcessedStatus } else { $null }
            $item['CreatedDateTime'] = if ($detail) { $detail.CreatedDateTime } else { $null }
            $item['LastModifiedDateTime'] = if ($detail) { $detail.LastModifiedDateTime } else { $null }
            $item['CreatorUPN'] = if ($detail) { $detail.CreatorUPN } else { $null }
            $item['LastModifiedUserName'] = if ($detail) { $detail.LastModifiedUserName } else { $null }
            $item['TrainingLocations'] = if ($detail) { @($detail.TrainingLocations) } else { @() }
            $item['IterationStats'] = if ($detail) { @($detail.IterationStats) } else { @() }
            $item['Metadata'] = $record
            $item['Model'] = $detail
        }

        [pscustomobject]$item
    }

    if ([string]::IsNullOrWhiteSpace($Name)) {
        return $output
    }

    return @($output | Where-Object { $_.Name -like $Name -or $_.DisplayName -like $Name })
}
