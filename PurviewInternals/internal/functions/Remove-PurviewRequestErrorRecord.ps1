function Remove-PurviewRequestErrorRecord {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Discarding a sensitive diagnostic is mandatory and requires no confirmation.')]
    param([System.Management.Automation.ErrorRecord]$Record)

    # The engine can put another ErrorRecord wrapping the same exception in history.
    for ($index = $global:Error.Count - 1; $index -ge 0; $index--) {
        if ([object]::ReferenceEquals($global:Error[$index], $Record) -or
            [object]::ReferenceEquals($global:Error[$index].Exception, $Record.Exception)) {
            $global:Error.RemoveAt($index)
        }
    }
}
