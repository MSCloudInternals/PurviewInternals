function Connect-PurviewPortal {
    [CmdletBinding(DefaultParameterSetName = 'Browser')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Manual')]
        $SccAuth,

        [Parameter(Mandatory, ParameterSetName = 'WebSession')]
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [Parameter(ParameterSetName = 'Browser')]
        [Parameter(ParameterSetName = 'Manual')]
        [Parameter(ParameterSetName = 'WebSession')]
        [string]$TenantId,

        [Parameter(ParameterSetName = 'Browser')]
        [Parameter(ParameterSetName = 'Manual')]
        [Parameter(ParameterSetName = 'WebSession')]
        [string]$ClientVersion,

        [Parameter(ParameterSetName = 'Browser')]
        [string]$Username,

        [Parameter(ParameterSetName = 'Browser')]
        [ValidateRange(30, 1800)]
        [int]$TimeoutSeconds = 300,

        [Parameter(ParameterSetName = 'Browser')]
        [string]$BrowserPath,

        [Parameter(ParameterSetName = 'Browser')]
        [string]$ProfilePath,

        [Parameter(ParameterSetName = 'Browser')]
        [switch]$ResetProfile,

        [Parameter(ParameterSetName = 'Browser')]
        [switch]$PrivateSession,

        [Parameter(ParameterSetName = 'Browser')]
        [Parameter(ParameterSetName = 'Manual')]
        [Parameter(ParameterSetName = 'WebSession')]
        [string]$UserAgent,

        [Parameter(ParameterSetName = 'Browser')]
        [Parameter(ParameterSetName = 'Manual')]
        [Parameter(ParameterSetName = 'WebSession')]
        [switch]$SkipValidation
    )

    switch ($PSCmdlet.ParameterSetName) {
        'Manual' {
            return Set-PurviewConnectionSettings -SccAuth $SccAuth -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $UserAgent -SkipValidation:$SkipValidation
        }
        'WebSession' {
            return Set-PurviewConnectionSettings -WebSession $WebSession -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $UserAgent -SkipValidation:$SkipValidation -AuthSource 'WebSession'
        }
        default {
            return Connect-PurviewPortalByBrowser -Username $Username -TenantId $TenantId -ClientVersion $ClientVersion -TimeoutSeconds $TimeoutSeconds -BrowserPath $BrowserPath -ProfilePath $ProfilePath -ResetProfile:$ResetProfile -PrivateSession:$PrivateSession -UserAgent $UserAgent -SkipValidation:$SkipValidation
        }
    }
}
