function Get-PurviewCatalogTypeDefinition {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateSet('Enum', 'Struct', 'Classification', 'Entity', 'Relationship', 'TermTemplate', 'BusinessMetadata', 'PolicyAttribute')]
        [string[]]$TypeCategory,

        [string]$Name,

        [string]$TenantId
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewCatalogTypeDefinition' -TenantId $TenantId -Headers @{
        Referer         = 'https://catalog.prod.ext.web.purview.azure.com/'
        'x-ms-useragent' = 'Purview'
    }
    $definitionMap = [ordered]@{
        Enum             = @($response.enumDefs)
        Struct           = @($response.structDefs)
        Classification   = @($response.classificationDefs)
        Entity           = @($response.entityDefs)
        Relationship     = @($response.relationshipDefs)
        TermTemplate     = @($response.termTemplateDefs)
        BusinessMetadata = @($response.businessMetadataDefs)
        PolicyAttribute  = @($response.policyAttributeDefs)
    }

    $selectedCategories = if ($PSBoundParameters.ContainsKey('TypeCategory') -and $TypeCategory.Count -gt 0) {
        @($TypeCategory)
    }
    else {
        @($definitionMap.Keys)
    }

    $definitions = foreach ($category in $selectedCategories) {
        $items = @($definitionMap[$category])
        if (-not [string]::IsNullOrWhiteSpace($Name)) {
            $items = @($items | Where-Object { $_.name -like $Name })
        }

        foreach ($item in $items) {
            [pscustomobject][ordered]@{
                Name                       = $item.name
                TypeCategory               = $category
                AtlasCategory              = $item.category
                Description                = $item.description
                TypeVersion                = $item.typeVersion
                ServiceType                = if ($item.PSObject.Properties['serviceType']) { $item.serviceType } else { $null }
                SuperTypes                 = @($item.superTypes)
                SubTypes                   = @($item.subTypes)
                EntityTypes                = if ($item.PSObject.Properties['entityTypes']) { @($item.entityTypes) } else { @() }
                RelationshipCategory       = if ($item.PSObject.Properties['relationshipCategory']) { $item.relationshipCategory } else { $null }
                RelationshipLabel          = if ($item.PSObject.Properties['relationshipLabel']) { $item.relationshipLabel } else { $null }
                Searchable                 = if ($item.PSObject.Properties['searchable']) { [bool]$item.searchable } else { $null }
                AttributeCount             = @($item.attributeDefs ?? @()).Count
                RelationshipAttributeCount = @($item.relationshipAttributeDefs ?? @()).Count
                BusinessAttributeCount     = @($item.businessAttributeDefs ?? @()).Count
                EnumValueCount             = @($item.elementDefs ?? @()).Count
                Raw                        = $item
            }
        }
    }

    return @($definitions)
}
