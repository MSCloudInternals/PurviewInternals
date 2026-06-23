function Resolve-PurviewEndpointDlpPathExclusionPlatform {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Windows', 'Mac')]
        [string]$Platform
    )

    switch ($Platform) {
        'Windows' {
            return [pscustomobject][ordered]@{
                Platform           = 'Windows'
                SettingName        = 'PathExclusion'
                DefaultSettingName = 'DefaultPathExclusionsEnabled'
                CaseSensitive      = $false
                Comparer           = [System.StringComparer]::OrdinalIgnoreCase
            }
        }
        'Mac' {
            return [pscustomobject][ordered]@{
                Platform           = 'Mac'
                SettingName        = 'MacPathExclusion'
                DefaultSettingName = 'MacDefaultPathExclusionsEnabled'
                CaseSensitive      = $true
                Comparer           = [System.StringComparer]::Ordinal
            }
        }
    }
}
