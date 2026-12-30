# Check only errors produced by this call, even when the caller's history is full.
function Assert-RedactedAdminFailure {
    param(
        [scriptblock]$Action,
        [string]$ExpectedMessage,
        [string]$Marker = 'PRIVATE-ADMIN-DETAIL',
        [switch]$Like,
        [switch]$NoInnerException
    )

    $history = $global:Error.ToArray()
    $records = [Collections.Generic.List[object]]::new()
    try {
        $global:Error.Clear()
        $caught = try { & $Action | ForEach-Object { $records.Add($_) } } catch { $_ }
        # Keep service text out of assertion diffs in the console and test XML.
        $matched = if ($null -eq $caught) {
            $false
        }
        elseif ($Like) {
            $caught.Exception.Message -like $ExpectedMessage
        }
        else {
            [string]::Equals($caught.Exception.Message, $ExpectedMessage, [StringComparison]::Ordinal)
        }
        $matched | Should -BeTrue -Because 'the command must throw the expected Admin failure'
        if ($NoInnerException) {
            ($null -eq $caught.Exception.InnerException) | Should -BeTrue -Because 'decoder details must be removed'
        }
        $records.Count | Should -Be 0
        # Also check unformatted text in case the console wraps a marker across lines.
        $errors = @($caught) + $global:Error.ToArray()
        $details = ($errors -join [Environment]::NewLine) + ($errors | Out-String)
        ($details -match [regex]::Escape($Marker)) | Should -BeFalse -Because 'service details must stay private'
    }
    finally {
        $global:Error.Clear()
        $global:Error.AddRange($history)
    }
}

# A valid first row must not escape when the next row contains an encoded error.
# The error has no ResultStatus that could independently trigger rejection.
function Get-AdminFailureResponse {
    $encoded = ConvertTo-Json -Compress -InputObject @('{"error":"PRIVATE-ADMIN-DETAIL"}')
    $body = @{ value = @(@{ Name = 'Pilot' }, @{ ResultData = $encoded }) }
    @{
        StatusCode = 200
        Headers    = @{ 'Content-Type' = 'application/json' }
        Content    = ConvertTo-Json -Depth 5 -Compress -InputObject $body
    }
}
