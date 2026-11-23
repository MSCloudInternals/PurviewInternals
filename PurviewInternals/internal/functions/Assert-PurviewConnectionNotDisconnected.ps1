function Assert-PurviewConnectionNotDisconnected {
    param([object]$Epoch)

    if (-not [object]::ReferenceEquals($Epoch, $script:purviewDisconnectEpoch)) {
        $ErrorActionPreference = 'Stop'
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [OperationCanceledException]::new('The Purview portal connection was disconnected during the operation. Run Connect-PurviewPortal to reconnect.'),
            'PurviewPortalDisconnected', 'OperationStopped', $null
        )
        throw $errorRecord
    }
}
