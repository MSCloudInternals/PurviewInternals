function Get-PurviewPolicyConfigMutationParameter {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$State,

        [AllowNull()]
        [object[]]$ApplicationGroups,

        [AllowNull()]
        [object[]]$PrinterGroups,

        [AllowNull()]
        [object[]]$RemovableMediaGroups,

        [AllowNull()]
        [object[]]$NetworkShareGroups,

        [AllowNull()]
        [object[]]$FileExtensionGroups,

        [AllowNull()]
        [object[]]$EndpointDlpSettings,

        [switch]$ClearPlaceholderOnlyEndpointDlpSettings,

        [switch]$PreserveEndpointDlpWireRows
    )

        # Set-PolicyConfig carries the endpoint list even for group and quarantine edits.
        if (-not $State.HasWritableEndpointDlpSettings) {
            throw 'Purview PolicyConfig did not include a readable endpoint DLP settings list.'
        }

        $resolvedApplicationGroups = if ($PSBoundParameters.ContainsKey('ApplicationGroups')) { @($ApplicationGroups) } else { @($State.ApplicationGroups) }
        $resolvedPrinterGroups = if ($PSBoundParameters.ContainsKey('PrinterGroups')) { @($PrinterGroups) } else { @($State.PrinterGroups) }
        $resolvedRemovableMediaGroups = if ($PSBoundParameters.ContainsKey('RemovableMediaGroups')) { @($RemovableMediaGroups) } else { @($State.RemovableMediaGroups) }
        $resolvedNetworkShareGroups = if ($PSBoundParameters.ContainsKey('NetworkShareGroups')) { @($NetworkShareGroups) } else { @($State.NetworkShareGroups) }
        $resolvedFileExtensionGroups = if ($PSBoundParameters.ContainsKey('FileExtensionGroups')) { @($FileExtensionGroups) } else { @($State.FileExtensionGroups) }
        $resolvedEndpointDlpSettings = if ($PSBoundParameters.ContainsKey('EndpointDlpSettings')) { @($EndpointDlpSettings) } else { @($State.EndpointDlpSettings) }

        # A placeholder-only list cannot confirm removal of the last named setting.
        if ($ClearPlaceholderOnlyEndpointDlpSettings -and -not ($resolvedEndpointDlpSettings | Where-Object Setting)) {
            $resolvedEndpointDlpSettings = @()
        }

        $wireRows = @(foreach ($row in $resolvedEndpointDlpSettings) {
            if (-not $PreserveEndpointDlpWireRows) {
                ConvertTo-PurviewPolicyConfigPswsString -InputObject $row
            }
            elseif ($State.OriginalEndpointDlpPswsRows -and $State.OriginalEndpointDlpPswsRows.ContainsKey($row)) {
                $State.OriginalEndpointDlpPswsRows[$row]
            }
            else {
                ConvertTo-Json -InputObject $row -Depth 100 -Compress
            }
        })

        $parameters = @{
            DlpAppGroupsPsws            = @($resolvedApplicationGroups | ForEach-Object { ConvertTo-PurviewPolicyConfigApplicationGroupPswsString -InputObject $_ })
            DlpPrinterGroups            = ConvertTo-PurviewEndpointDlpGroupJson -Groups $resolvedPrinterGroups
            DlpRemovableMediaGroups     = ConvertTo-PurviewEndpointDlpGroupJson -Groups $resolvedRemovableMediaGroups
            DlpNetworkShareGroups       = ConvertTo-PurviewEndpointDlpGroupJson -Groups $resolvedNetworkShareGroups
            EndpointDlpGlobalSettingsPsws = $wireRows
            SiteGroupsPsws              = @($State.Record.SiteGroupsPsws ?? @())
            DlpExtensionGroups          = ConvertTo-PurviewEndpointDlpGroupJson -Groups $resolvedFileExtensionGroups
        }

        $whenChangedUtc = $State.Record.PSObject.Properties['WhenChangedUTC']
        if ($whenChangedUtc.Value -is [string] -and -not [string]::IsNullOrWhiteSpace($whenChangedUtc.Value)) {
            $parameters.ConcurrencyToken = $whenChangedUtc.Value
        }

        return $parameters
    }
