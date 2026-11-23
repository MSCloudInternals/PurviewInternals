function Assert-PurviewConnectionNotDisconnected {
    param(
        [object]$Epoch,

        [switch]$AfterDispatch,

        [object]$ConnectionRevision
    )

    if (-not [object]::ReferenceEquals($Epoch, $script:purviewDisconnectEpoch)) {
        $errorId = 'PurviewPortalDisconnected'
        $message = 'The Purview portal connection was disconnected during the operation.'
        if (-not $AfterDispatch) {
            $message += ' Run Connect-PurviewPortal to reconnect.'
        }
    }
    elseif ($PSBoundParameters.ContainsKey('ConnectionRevision') -and
        -not [object]::ReferenceEquals($ConnectionRevision, $script:purviewConnectionRevision)) {
        $errorId = 'PurviewPortalConnectionChanged'
        $message = 'The active Purview portal connection changed during the operation.'
        if (-not $AfterDispatch) {
            $message += ' Review the change and run the command again.'
        }
    }
    else {
        return
    }

    if ($AfterDispatch) {
        $message += ' A request was already attempted. Check the outcome before retrying.'
    }

    $ErrorActionPreference = 'Stop'
    $errorRecord = [System.Management.Automation.ErrorRecord]::new(
        [OperationCanceledException]::new($message),
        $errorId, 'OperationStopped', $null
    )
    throw $errorRecord
}
