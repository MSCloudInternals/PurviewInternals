function Update-PurviewEDiscoveryCaseAdmin {
    <#
    .SYNOPSIS
    Replaces the tenant's eDiscovery administrator list.

    .DESCRIPTION
    Runs Update-eDiscoveryCaseAdmin through the Purview Admin API. Use WhatIf to preview the replacement.

    .PARAMETER Users
    The complete list of eDiscovery administrators. Each entry is trimmed and must contain a nonblank user identifier.

    .PARAMETER AdditionalParameters
    Extra parameters for Update-eDiscoveryCaseAdmin. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the administrator records after verifying the replacement list in up to three reads.

    .EXAMPLE
    Update-PurviewEDiscoveryCaseAdmin -Users 'reviewer@example.com', 'auditor@example.com' -WhatIf

    Previews the complete list of case administrators. Include every administrator you want to keep.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string[]]$Users,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        $trimmedUsers = foreach ($user in $Users) {
            if ([string]::IsNullOrWhiteSpace($user)) {
                throw 'Specify at least one user and ensure that every user identifier is nonblank.'
            }
            $user.Trim()
        }
        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters
        $parameters.Users = [string[]]@($trimmedUsers)
        $parameters.Confirm = $false
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
        if ([string]::IsNullOrWhiteSpace($TenantId)) {
            $TenantId = $connectionGuard.ConnectionTenantId
        }

        if ($PSCmdlet.ShouldProcess($TenantId, 'Replace Purview eDiscovery case administrators')) {
            $change = @{
                CmdletName      = 'Update-eDiscoveryCaseAdmin'
                Parameters      = $parameters
                RefererPath     = '/ediscovery'
                ClientPage      = 'ediscovery@scc'
                TenantId        = $TenantId
                ConnectionGuard = $connectionGuard
            }
            Invoke-PurviewComplianceAdminChange @change
            if (-not $PassThru) {
                return
            }

            $expected = [System.Collections.Generic.HashSet[string]]::new($parameters.Users, [StringComparer]::OrdinalIgnoreCase)
            $readbackFailure = 'Update-eDiscoveryCaseAdmin completed, but PassThru could not confirm the administrator list.'
            for ($attempt = 1; $attempt -le 3; $attempt++) {
                if ($attempt -gt 1) {
                    Start-Sleep -Milliseconds 1500
                }
                Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
                try {
                    $records = @(Get-PurviewEDiscoveryCaseAdmin -TenantId $TenantId -ErrorAction Stop)
                }
                catch {
                    Remove-PurviewRequestErrorRecord -Record $_
                    Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
                    if (($_.FullyQualifiedErrorId -split ',', 2)[0] -eq 'PurviewAdminReadTransient') {
                        continue
                    }
                    throw $readbackFailure
                }
                Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
                if ($records.Count -ne $expected.Count) {
                    continue
                }
                $remaining = [System.Collections.Generic.HashSet[string]]::new($expected, [StringComparer]::OrdinalIgnoreCase)
                $seenIds = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
                foreach ($record in $records) {
                    $stableIds = @(
                        Get-PurviewComplianceAssignedGuid -Value $record.Identity
                        foreach ($field in 'UserId', 'AdminId', 'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'Id') {
                            Get-PurviewComplianceIdentifier -Value $record.$field
                        }
                    )
                    if ($seenIds.Overlaps([string[]]$stableIds)) {
                        break
                    }
                    $seenIds.UnionWith([string[]]$stableIds)
                    $identity = Get-PurviewComplianceIdentifier -Value $record.Identity
                    $addresses = @(
                        Get-PurviewComplianceIdentifier -Value $record.UserPrincipalName
                        Get-PurviewComplianceIdentifier -Value $record.PrimarySmtpAddress
                    )
                    if ($identity -like '*@*' -and $addresses.Count -and
                        -not (Test-PurviewComplianceIdentifierMatch -Target $identity -Values $addresses)) {
                        break
                    }
                    $principals = @(
                        $addresses
                        if ($identity) { $identity }
                        Get-PurviewComplianceIdentifier -Value $record.User
                    )
                    if (-not $principals.Count) {
                        $principals = @(Get-PurviewComplianceIdentifier -Value $record.Name)
                    }
                    $matchesForRecord = @(
                        ($principals + $stableIds) |
                            Where-Object { $expected.Contains($_) } |
                            Sort-Object -Unique
                    )
                    if ($matchesForRecord.Count -ne 1 -or -not $remaining.Remove($matchesForRecord[0])) {
                        break
                    }
                }
                if ($remaining.Count -eq 0) {
                    return $records
                }
            }
            throw $readbackFailure
        }
    }
}
