function Wait-PurviewPolicyConfigReadback {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [scriptblock]$Read,

        [Parameter(Mandatory)]
        [Alias('Matches')]
        [scriptblock]$Predicate,

        [Parameter(Mandatory)]
        [string]$SettingName,

        [string]$ErrorId = 'PurviewEndpointDlpWriteUnconfirmed',

        [object]$Epoch,

        [object]$ConnectionRevision
    )

    $delays = @(0, 1, 2, 2, 2)
    $guard = @{ Epoch = $Epoch; ConnectionRevision = $ConnectionRevision; AfterDispatch = $true }
    foreach ($delay in $delays) {
        if ($delay -gt 0) {
            Start-Sleep -Seconds $delay
        }
        Assert-PurviewConnectionNotDisconnected @guard
        try {
            $saved = & $Read
        }
        catch {
            Assert-PurviewConnectionNotDisconnected @guard
            if ($_.FullyQualifiedErrorId -match '^PurviewPortal(Disconnected|ConnectionChanged)') {
                throw
            }
            continue
        }
        Assert-PurviewConnectionNotDisconnected @guard

        if (& $Predicate $saved) {
            return $saved
        }
    }

    $exception = [System.InvalidOperationException]::new(
        "Purview PolicyConfig readback could not confirm the requested $SettingName change after $($delays.Count) attempts. Check the setting in Purview before retrying."
    )
    $ErrorActionPreference = 'Stop'
    throw [System.Management.Automation.ErrorRecord]::new($exception, $ErrorId, 'InvalidResult', $null)
}
