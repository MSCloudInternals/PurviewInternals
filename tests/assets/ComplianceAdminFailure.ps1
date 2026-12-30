# Check only errors produced by this call, even when the caller's history is full.
function Assert-RedactedAdminFailure {
    param([scriptblock]$Action, [string]$ExpectedMessage)

    $history = $global:Error.ToArray()
    $records = [Collections.Generic.List[object]]::new()
    try {
        $global:Error.Clear()
        $caught = try { & $Action | ForEach-Object { $records.Add($_) } } catch { $_ }
        $caught.Exception.Message | Should -BeExactly $ExpectedMessage
        $records.Count | Should -Be 0
        ($global:Error | Out-String) | Should -Not -Match 'PRIVATE-ADMIN-DETAIL'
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
