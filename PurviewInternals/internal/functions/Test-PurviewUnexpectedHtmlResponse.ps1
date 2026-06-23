function Test-PurviewUnexpectedHtmlResponse {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowEmptyString()]
        [string]$Content
    )

    if ([string]::IsNullOrWhiteSpace($Content)) {
        return $false
    }

    $trimmedContent = $Content.TrimStart()
    return (
        $trimmedContent.StartsWith('<!DOCTYPE html', [System.StringComparison]::OrdinalIgnoreCase) -or
        $trimmedContent.StartsWith('<html', [System.StringComparison]::OrdinalIgnoreCase) -or
        $trimmedContent -match '<title>.*(Microsoft Purview|Microsoft Entra|Sign in).*<\/title>'
    )
}
