Describe 'Get-PurviewCatalogTypeDefinition definition counts' {
    BeforeEach {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { throw 'Unexpected registered route' }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            @'
{
  "enumDefs": [
    { "name": "missing", "category": "ENUM" },
    { "name": "null", "category": "ENUM", "elementDefs": null },
    { "name": "empty", "category": "ENUM", "elementDefs": [] },
    { "name": "populated", "category": "ENUM", "elementDefs": [{ "value": "Draft" }, { "value": "Published" }] }
  ],
  "entityDefs": [
    { "name": "missing", "category": "ENTITY" },
    {
      "name": "null", "category": "ENTITY",
      "attributeDefs": null, "relationshipAttributeDefs": null, "businessAttributeDefs": null
    },
    {
      "name": "empty", "category": "ENTITY",
      "attributeDefs": [], "relationshipAttributeDefs": [], "businessAttributeDefs": []
    },
    {
      "name": "populated", "category": "ENTITY", "serviceType": "AzureStorage",
      "attributeDefs": [{ "name": "name" }, { "name": "qualifiedName" }],
      "relationshipAttributeDefs": [{ "name": "columns" }],
      "businessAttributeDefs": { "name": "owner" }
    }
  ]
}
'@ | ConvertFrom-Json
        } -ParameterFilter { $Name -eq 'GetPurviewCatalogTypeDefinition' }
    }

    It 'enumerates all real definitions when other categories are absent' {
        $items = @(Get-PurviewCatalogTypeDefinition)
        $items | Should -HaveCount 8
        foreach ($category in 'Enum', 'Entity') {
            $names = @($items | Where-Object TypeCategory -eq $category | ForEach-Object Name)
            Should -ActualValue $names -Be @('missing', 'null', 'empty', 'populated')
        }
    }

    It 'reports zero counts for <Name> collections on <Category> definitions' -ForEach @(
        @{ Name = 'missing'; Category = 'Enum' }
        @{ Name = 'null'; Category = 'Enum' }
        @{ Name = 'empty'; Category = 'Enum' }
        @{ Name = 'missing'; Category = 'Entity' }
        @{ Name = 'null'; Category = 'Entity' }
        @{ Name = 'empty'; Category = 'Entity' }
    ) {
        $result = @(Get-PurviewCatalogTypeDefinition -TypeCategory $Category -Name $Name)
        $result | Should -HaveCount 1
        $result[0].TypeCategory | Should -Be $Category
        $counts = @($result[0].AttributeCount, $result[0].RelationshipAttributeCount, $result[0].BusinessAttributeCount, $result[0].EnumValueCount)
        Should -ActualValue $counts -Be @(0, 0, 0, 0)
    }

    It 'counts populated enum elements and preserves the raw definition' {
        $result = Get-PurviewCatalogTypeDefinition -TypeCategory Enum -Name 'pop*'
        $result.Name | Should -Be 'populated'
        $result.AtlasCategory | Should -Be 'ENUM'
        $result.EnumValueCount | Should -Be 2
        $result.Raw.elementDefs[1].value | Should -Be 'Published'
    }

    It 'counts attribute arrays and a wrapped single attribute while preserving the raw definition' {
        $result = Get-PurviewCatalogTypeDefinition -TypeCategory Entity -Name 'pop*'
        $result.Name | Should -Be 'populated'
        $result.ServiceType | Should -Be 'AzureStorage'
        $result.AttributeCount | Should -Be 2
        $result.RelationshipAttributeCount | Should -Be 1
        $result.BusinessAttributeCount | Should -Be 1
        $result.Raw.businessAttributeDefs.name | Should -Be 'owner'
    }
}
