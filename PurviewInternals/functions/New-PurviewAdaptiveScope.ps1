function New-PurviewAdaptiveScope {
    <#
    .SYNOPSIS
    Creates a Purview adaptive scope.

    .DESCRIPTION
    Previewing with WhatIf makes no service request and returns no scope.

    .PARAMETER PassThru
    Reads the named scope after an approved create and returns it if found.

    .EXAMPLE
    New-PurviewAdaptiveScope -Name 'Finance employees' -RawQuery '(Department -eq "Finance")' -WhatIf

    Previews creation of the adaptive scope without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [string]$RawQuery,

        [string]$Description,

        [string]$LocationType = 'User',

        [string]$TenantId,

        [switch]$PassThru
    )

    $parameters = [ordered]@{
        Name         = $Name
        LocationType = $LocationType
        RawQuery     = $RawQuery
    }

    if ($PSBoundParameters.ContainsKey('Description')) {
        $parameters.Comment = $Description
    }

    $disconnectEpoch = $script:purviewDisconnectEpoch
    $connectionRevision = $script:purviewConnectionRevision
    if ($PSCmdlet.ShouldProcess($Name, 'Create Purview adaptive scope')) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $response = Invoke-PurviewAdminApiCommand -CmdletName 'New-AdaptiveScope' -RefererPath '/settings/adaptivescope' -ClientPage 'adaptivescope@permission' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{
            'x-clientpkgversion' = '1.1.722.14'
            'x-servicetype'      = 'Ucc'
        }

        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
        $errorMessage = Get-PurviewAdminApiErrorMessage -Response $response
        if (-not [string]::IsNullOrWhiteSpace($errorMessage)) {
            throw "Creating adaptive scope '$Name' failed. $errorMessage"
        }

        if ($PassThru) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            try {
                $record = Get-PurviewAdaptiveScope -TenantId $TenantId -Name $Name | Where-Object { $_.Name -eq $Name -or $_.DisplayName -eq $Name } | Select-Object -First 1
            }
            catch {
                Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
                throw
            }
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            if ($null -ne $record) { return $record }
        }
    }
}
