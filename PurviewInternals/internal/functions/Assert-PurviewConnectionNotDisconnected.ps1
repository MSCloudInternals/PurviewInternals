function Assert-PurviewConnectionNotDisconnected {
    param(
        [object]$Epoch,

        [switch]$AfterDispatch
    )

    if (-not [object]::ReferenceEquals($Epoch, $script:purviewDisconnectEpoch)) {
        $ErrorActionPreference = 'Stop'
        $message = 'The Purview portal connection was disconnected during the operation.'
        if ($AfterDispatch) {
            $message += ' A request was already attempted. Check the outcome before retrying.'
        }
        else {
            $message += ' Run Connect-PurviewPortal to reconnect.'
        }
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [OperationCanceledException]::new($message),
            'PurviewPortalDisconnected', 'OperationStopped', $null
        )
        throw $errorRecord
    }
}
