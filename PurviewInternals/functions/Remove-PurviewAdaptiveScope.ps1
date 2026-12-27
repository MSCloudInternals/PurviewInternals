function Remove-PurviewAdaptiveScope {
    <#
    .SYNOPSIS
    Removes the specified adaptive scope from Purview.

    .EXAMPLE
    Remove-PurviewAdaptiveScope -Identity 'Finance employees' -WhatIf

    Previews removal of the adaptive scope without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [Alias('ScopeId', 'Guid', 'ImmutableId')]
        [string]$Identity,

        [string]$TenantId
    )

    process {
        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $scopes = @(Get-PurviewAdaptiveScope -TenantId $TenantId)
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $matchedScopes = @(
            $scopes | Where-Object {
                $_.Name -eq $Identity -or
                $_.DisplayName -eq $Identity -or
                $_.ScopeId -eq $Identity -or
                $_.Guid -eq $Identity -or
                $_.ImmutableId -eq $Identity -or
                $_.Identity -eq $Identity
            }
        )

        if ($matchedScopes.Count -eq 0) {
            throw "No adaptive scope matched identity '$Identity'."
        }

        if ($matchedScopes.Count -gt 1) {
            throw "Multiple adaptive scopes matched identity '$Identity'. Use a more specific identity."
        }

        $adaptiveScope = $matchedScopes[0]
        $scopeName = [string]$adaptiveScope.Name

        if ($PSCmdlet.ShouldProcess($adaptiveScope.DisplayName, 'Remove Purview adaptive scope')) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $response = Invoke-PurviewAdminApiCommand -CmdletName 'Remove-AdaptiveScope' -RefererPath '/settings/adaptivescope' -ClientPage 'adaptivescope@permission' -TenantId $TenantId -Parameters @{
                Identity = $scopeName
            } -AdditionalHeaders @{
                'x-clientpkgversion' = '1.1.722.14'
                'x-servicetype'      = 'Ucc'
            }

            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            $errorMessage = Get-PurviewAdminApiErrorMessage -Response $response
            if (-not [string]::IsNullOrWhiteSpace($errorMessage)) {
                throw "Removing adaptive scope '$($adaptiveScope.DisplayName)' failed. $errorMessage"
            }
        }
    }
}
