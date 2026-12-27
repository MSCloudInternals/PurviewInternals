function Get-PurviewAdaptiveScope {
    <#
    .SYNOPSIS
    Gets adaptive scopes from Purview.

    .EXAMPLE
    Get-PurviewAdaptiveScope -Name 'Finance employees'

    Returns matching adaptive scopes for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [Alias('Identity', 'ScopeId', 'ImmutableId', 'AdaptiveScopeId')]
        [string]$Id,

        [string]$LocationType,

        [string]$Mode,

        [switch]$DisabledOnly,

        [string]$TenantId
    )

    $resolveValue = {
        param(
            [object]$InputObject,
            [string[]]$CandidateNames
        )

        foreach ($candidateName in $CandidateNames) {
            if ($InputObject.PSObject.Properties.Name -contains $candidateName) {
                $candidateValue = $InputObject.$candidateName
                if ($null -ne $candidateValue -and -not [string]::IsNullOrWhiteSpace([string]$candidateValue)) {
                    return $candidateValue
                }
            }
        }

        return $null
    }

    $headers = Get-PurviewPageHeader -Page 'AdaptiveScope' -TenantId $TenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewAdaptiveScope' -Headers $headers -TenantId $TenantId
    $scopes = @(Resolve-PurviewDataInsightsResult -Response $response -ResourceName 'AdaptiveScope')

    $output = foreach ($scope in $scopes) {
        $scopeName = & $resolveValue $scope @('Name')
        $scopeId = & $resolveValue $scope @('ImmutableId', 'Guid', 'ExchangeObjectId', 'Identity', 'Id')
        $identity = & $resolveValue $scope @('Identity', 'Id')
        $identity = $identity ?? $scopeId ?? $scopeName
        $guid = & $resolveValue $scope @('Guid')
        $immutableId = & $resolveValue $scope @('ImmutableId')
        $filterConditions = if ($scope.PSObject.Properties.Name -contains 'FilterConditions') { [string]$scope.FilterConditions } else { $null }
        $rawQuery = if ($scope.PSObject.Properties.Name -contains 'RawQuery') { [string]$scope.RawQuery } else { $null }

        [pscustomobject][ordered]@{
            Name                   = if ($null -ne $scopeName) { [string]$scopeName } else { $null }
            DisplayName            = if ($null -ne $scopeName) { [string]$scopeName } else { $null }
            ScopeId                = if ($null -ne $scopeId) { [string]$scopeId } else { $null }
            Identity               = if ($null -ne $identity) { [string]$identity } else { $null }
            Guid                   = if ($null -ne $guid) { [string]$guid } else { $null }
            ImmutableId            = if ($null -ne $immutableId) { [string]$immutableId } else { $null }
            LocationType           = if ($scope.PSObject.Properties.Name -contains 'LocationType') { [string]$scope.LocationType } else { $null }
            AdministrativeUnit     = if ($scope.PSObject.Properties.Name -contains 'AdministrativeUnit') { [string]$scope.AdministrativeUnit } else { $null }
            ExternalIdentity       = if ($scope.PSObject.Properties.Name -contains 'ExternalIdentity') { [string]$scope.ExternalIdentity } else { $null }
            Query                  = if (-not [string]::IsNullOrWhiteSpace($rawQuery)) { $rawQuery } else { $filterConditions }
            RawQuery               = $rawQuery
            FilterConditions       = $filterConditions
            IsRawQueryEnabled      = ConvertFrom-PurviewBooleanValue (& $resolveValue $scope @('IsRawQueryEnabled'))
            IsImplicitAdaptiveScope = ConvertFrom-PurviewBooleanValue (& $resolveValue $scope @('IsImplicitAdaptiveScope'))
            ReadOnly               = ConvertFrom-PurviewBooleanValue (& $resolveValue $scope @('ReadOnly'))
            Disabled               = ConvertFrom-PurviewBooleanValue (& $resolveValue $scope @('Disabled'))
            IsValid                = ConvertFrom-PurviewBooleanValue (& $resolveValue $scope @('IsValid'))
            Mode                   = if ($scope.PSObject.Properties.Name -contains 'Mode') { [string]$scope.Mode } else { $null }
            Workload               = if ($scope.PSObject.Properties.Name -contains 'Workload') { [string]$scope.Workload } else { $null }
            PolicyId               = if ($scope.PSObject.Properties.Name -contains 'Policy') { [string]$scope.Policy } else { $null }
            Description            = if ($scope.PSObject.Properties.Name -contains 'Comment') { [string]$scope.Comment } else { $null }
            Priority               = ConvertFrom-PurviewIntegerValue $scope.PSObject.Properties['Priority']?.Value
            CreatedBy              = if ($scope.PSObject.Properties.Name -contains 'CreatedBy') { [string]$scope.CreatedBy } else { $null }
            LastModifiedBy         = if ($scope.PSObject.Properties.Name -contains 'LastModifiedBy') { [string]$scope.LastModifiedBy } else { $null }
            CreatedDateTime        = ConvertFrom-PurviewDateTimeValue (& $resolveValue $scope @('WhenCreatedUTC', 'WhenCreated'))
            LastModifiedDateTime   = ConvertFrom-PurviewDateTimeValue (& $resolveValue $scope @('WhenChangedUTC', 'WhenChanged'))
            Raw                    = $scope
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.Name -like $Name -or $_.DisplayName -like $Name })
    }

    if (-not [string]::IsNullOrWhiteSpace($Id)) {
        $output = @(
            $output | Where-Object {
                $_.ScopeId -eq $Id -or
                $_.Guid -eq $Id -or
                $_.ImmutableId -eq $Id -or
                $_.Identity -eq $Id
            }
        )
    }

    if (-not [string]::IsNullOrWhiteSpace($LocationType)) {
        $output = @($output | Where-Object { $_.LocationType -eq $LocationType })
    }

    if (-not [string]::IsNullOrWhiteSpace($Mode)) {
        $output = @($output | Where-Object { $_.Mode -eq $Mode })
    }

    if ($DisabledOnly) {
        $output = @($output | Where-Object Disabled)
    }

    return @($output)
}
