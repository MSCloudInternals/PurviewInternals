Describe 'Internal response record conversions' {
    It 'reads both deletion aliases without treating nonempty strings or arrays as true' {
        InModuleScope PurviewInternals {
            foreach ($name in 'isDeleted', 'Deleted') {
                $row = [pscustomobject]@{ $name = 'false' }
                (ConvertTo-PurviewInsiderRiskCustomIndicatorRecord $row).IsDeleted | Should -BeFalse
                $row.$name = $true
                (ConvertTo-PurviewInsiderRiskCustomIndicatorRecord $row).IsDeleted | Should -BeTrue
                foreach ($invalid in 'yes', 1, @($true), "false`0", $null) {
                    $row.$name = $invalid
                    $record = ConvertTo-PurviewInsiderRiskCustomIndicatorRecord $row
                    $null -eq $record.IsDeleted | Should -BeTrue
                    [object]::ReferenceEquals($record.Raw, $row) | Should -BeTrue
                }
            }
        }
    }

    It 'ignores incomplete and nonscalar audit timestamps and uses the next complete date' {
        InModuleScope PurviewInternals {
            $search = @{ Records = @(
                @{ CreatedTimeUtc = '2026-01'; CreationTime = '12:34'; CreationDate = @('2026-01-02') }
                @{ CreatedTimeUtc = "2026-01-03T00:00:00Z`0"; CreationTime = 'not a date' }
            ) }
            $summary = ConvertTo-PurviewAuditSearchSummary $search
            $null -eq $summary.EarliestCreationTime | Should -BeTrue
            $null -eq $summary.LatestCreationTime | Should -BeTrue
            $search.Records[1].CreationDate = '2026-02-03T13:00:00+01:00'
            $summary = ConvertTo-PurviewAuditSearchSummary $search
            $summary.EarliestCreationTime.ToString('u') | Should -BeExactly '2026-02-03 12:00:00Z'
            $summary.LatestCreationTime | Should -Be $summary.EarliestCreationTime
        }
    }

    It 'rejects malformed flags in application filters and printer records' {
        InModuleScope PurviewInternals {
            foreach ($invalid in 'yes', 1, @('true'), "true`0") {
                $state = [pscustomobject]@{
                    ApplicationGroups = @(@{ Apps = @(@{ FfeEnabled = $invalid; Quarantine = 'false' }) })
                    PrinterGroups = @(@{ printers = @(@{ usbPrinter = $invalid; printToFile = 'true' }) })
                }
                $app = (ConvertTo-PurviewEndpointDlpApplicationGroup -State $state).Applications[0]
                $null -eq $app.FastFileEnumerationEnabled | Should -BeTrue
                $app.Quarantine | Should -BeFalse
                @(ConvertTo-PurviewEndpointDlpApplicationGroup -State $state -FfeEnabledOnly) | Should -HaveCount 0
                $printer = (ConvertTo-PurviewEndpointDlpPrinterGroup -State $state).Printers[0]
                $null -eq $printer.UsbPrinter | Should -BeTrue
                $printer.PrintToFile | Should -BeTrue
            }
        }
    }

    It 'validates DLP scalar settings before flattening or decoding their values' {
        InModuleScope PurviewInternals {
            foreach ($invalid in 'unknown', '2147483648', -2147483649L, '1.5', @('1'), '[1]', "1`0") {
                $state = [pscustomobject]@{ EndpointDlpSettings = @(
                    [pscustomobject]@{ Setting = 'DailyBandwidthLimitInMB'; Value = $invalid }
                    [pscustomobject]@{ Setting = 'CustomBusinessJustificationNotification'; Value = $invalid }
                    [pscustomobject]@{ Setting = 'TraceFileRetentionInDays'; Value = ' +0090 ' }
                    [pscustomobject]@{ Setting = 'TraceFolderSizeLimitInMB'; Value = 2147483647L }
                    [pscustomobject]@{ Setting = 'AuditFileActivity'; Value = @('true') }
                    [pscustomobject]@{ Setting = 'AdvancedClassificationEnabled'; Value = "true`0" }
                    [pscustomobject]@{ Setting = 'BandwidthLimitEnabled'; Value = 'false' }
                    [pscustomobject]@{ Setting = 'OtherLimit'; Value = '99999999999999999999' }
                    [pscustomobject]@{ Setting = 'OtherFlag'; Value = 'true' }
                    [pscustomobject]@{ Setting = 'PathExclusion'; Value = '123' }
                ) }
                $result = ConvertTo-PurviewEndpointDlpSetting $state
                foreach ($field in 'DailyBandwidthLimitInMb', 'BusinessJustificationModeId', 'BusinessJustificationMode',
                    'AuditFileActivityEnabled', 'AdvancedClassificationEnabled') {
                    $null -eq $result.$field | Should -BeTrue -Because $field
                }
                $result.TraceFileRetentionInDays | Should -Be 90
                $result.TraceFolderSizeLimitInMb | Should -BeOfType ([int])
                $result.BandwidthLimitEnabled | Should -BeFalse
                $null -eq $result.SettingsByName.OtherLimit[0].Value | Should -BeTrue
                $result.SettingsByName.OtherFlag[0].Value | Should -BeTrue
                $result.PathExclusions[0] | Should -BeOfType ([string])
                [object]::ReferenceEquals($result.SettingsByName.DailyBandwidthLimitInMB[0].Raw, $state.EndpointDlpSettings[0]) | Should -BeTrue
            }
        }
    }

    It 'never confirms malformed scalar or application readbacks' {
        InModuleScope PurviewInternals {
            foreach ($invalid in "1`0", @('1'), '2147483648') {
                Test-PurviewEndpointDlpScalarValue -Value $invalid -Expected 1 | Should -BeFalse
                Test-PurviewEndpointDlpScalarValue -Value $invalid -Expected $null | Should -BeFalse
                $row = [pscustomobject]@{ Setting = 'Cap'; Value = $invalid }
                { Get-PurviewEndpointDlpScalarReadbackExpectation -Rows @($row) -Changes @{} -SiblingTypes @{ Cap = [int] } } |
                    Should -Throw -ExpectedMessage '*valid scalar value*'
            }
            $entry = [pscustomobject]@{ Setting = 'UnallowedApp'; Value = 'Editor'; Executable = 'edit.exe'; FfeEnabled = 'false' }
            $actual = $entry.PSObject.Copy()
            $record = [pscustomobject]@{ EndpointDlpGlobalSettings = @($actual) }
            foreach ($invalid in "false`0", @($false), 'off') {
                $actual.FfeEnabled = $invalid
                Test-PurviewEndpointDlpUnallowedEntryReadback -Record $record -Expected @($entry) | Should -BeFalse
            }
            $actual.FfeEnabled = $false
            Test-PurviewEndpointDlpUnallowedEntryReadback -Record $record -Expected @($entry) | Should -BeTrue
        }
    }
}

Describe 'Internal authentication response conversions' {
    It 'skips cookies with explicit null restrictions but accepts missing restrictions' {
        InModuleScope PurviewInternals {
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $cookie = @{ WebSession = $session; Name = 'fixture'; Value = 'test'; Domain = 'example.test' }
            foreach ($flag in 'secure', 'httpOnly') {
                $fields = @{ $flag = $null }
                foreach ($metadata in $fields, ([pscustomobject]$fields)) {
                    Add-PurviewAuthCookie @cookie -Metadata $metadata
                    $session.Cookies.Count | Should -Be 0 -Because "$flag is explicitly null"
                }
            }
            Add-PurviewAuthCookie @cookie -Metadata ([pscustomobject]@{})
            Add-PurviewAuthCookie -WebSession $session -Name 'manual' -Value 'test' -Domain 'example.test'
            $session.Cookies.Count | Should -Be 2
        }
    }

    It 'skips a browser cookie with an unreadable restriction and preserves valid flags' {
        InModuleScope PurviewInternals {
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            foreach ($invalid in 'unknown', "true`0", @($false)) {
                Add-PurviewAuthCookie -WebSession $session -Name 'fixture' -Value 'test' -Domain 'example.test' -Metadata @{
                    secure = $invalid
                    httpOnly = $true
                }
                $session.Cookies.Count | Should -Be 0
            }
            Add-PurviewAuthCookie -WebSession $session -Name 'fixture' -Value 'test' -Domain 'example.test' -Metadata @{
                secure = 'true'
                httpOnly = 'false'
            }
            $cookie = $session.Cookies.GetCookies('https://example.test/')['fixture']
            $cookie.Secure | Should -BeTrue
            $cookie.HttpOnly | Should -BeFalse
        }
    }

    It 'preserves false and rejects nonscalar or corrupt browser fetch results' {
        InModuleScope PurviewInternals -Parameters @{ Profile = $TestDrive } {
            Mock Resolve-PurviewBrowserPath { 'offline' }
            Mock Get-PurviewUnusedTcpPort { 9222 }
            Mock Open-PurviewSsoProfile {}
            Mock Start-PurviewBrowserProcess {}
            Mock Start-Sleep {}
            Mock Get-PurviewBrowserCdpVersion { @{ webSocketDebuggerUrl = 'ws://offline' } }
            Mock Get-PurviewBrowserPreferredTargetContext {
                @{ Type = 'page'; Url = 'https://purview.microsoft.com/'; WebSocketUrl = 'ws://offline' }
            }
            Mock Invoke-PurviewBrowserDevToolsCommand {
                @{ result = @{ value = ('{"statusCode":200,"ok":' + $flagJson + '}') } }
            }
            $flagJson = '"false"'
            $request = @{ Uri = 'https://purview.microsoft.com/fixture'; ProfilePath = $Profile }
            (Invoke-PurviewBrowserContextRequest @request).Ok | Should -BeFalse
            foreach ($flagJson in '[true]', '"true\u0000"', '"unknown"') {
                $null -eq (Invoke-PurviewBrowserContextRequest @request).Ok | Should -BeTrue
            }
        }
    }

    It 'requires explicit booleans for MFA selection, success and native bridge flags' {
        InModuleScope PurviewInternals {
            foreach ($flag in 'yes', "true`0", @($true), 1, 'false') {
                $state = @{ arrUserProofs = @(
                    @{ authMethodId = 'PhoneAppOTP'; isDefault = 'true' }
                    @{ authMethodId = 'OneWaySMS'; isDefault = $flag }
                ) }
                $options = Get-PurviewSupportedMfaOption $state
                $options[0].AuthMethodId | Should -BeExactly 'PhoneAppOTP'
                if ($flag -is [string] -and $flag -eq 'false') {
                    $options[1].IsDefault | Should -BeFalse
                }
                else {
                    $null -eq $options[1].IsDefault | Should -BeTrue
                }
                Test-PurviewMfaAuthSucceeded @{ ResultValue = 'Success'; Success = $flag } | Should -BeFalse
                Test-PurviewPhoneSignInNativeBridgeFlow @{ fIsPasskey = $flag; fEnableNativeBridgeErrors = $true } | Should -BeFalse
                Test-PurviewPhoneSignInNativeBridgeFlow @{ fIsPasskey = $true; fEnableWebNativeBridgeLoadFix = $flag } | Should -BeFalse
            }
            Test-PurviewMfaAuthSucceeded @{ ResultValue = 'Success'; Success = 'true' } | Should -BeTrue
            Test-PurviewPhoneSignInNativeBridgeFlow @{ fIsPasskey = $true; fEnableWebNativeBridgeInterstitialUx = 'true' } | Should -BeTrue
        }
    }

    It 'accepts only unsigned in-range phone challenge state codes' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewAuthRestMethod { @{ State = $code; SessionLookupKey = 'fixture' } }
            $request = @{
                Session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                AuthState = @{ urlGetOneTimeCode = 'https://login.microsoftonline.com/fixture' }
                FlowToken = 'fixture'
            }
            foreach ($code in 'bad', '-1', -1, '+1', '2147483648', 2147483648L, @('2'), "2`0") {
                $null -eq (Invoke-PurviewPhoneSignInStartRemoteNgcChallenge @request).State | Should -BeTrue
            }
            $code = '002'
            (Invoke-PurviewPhoneSignInStartRemoteNgcChallenge @request).State | Should -Be 2
        }
    }

    It 'does not allow truthy strings or arrays to override a SAS error or request GET polling' {
        InModuleScope PurviewInternals {
            Mock Start-Sleep {}
            Mock Invoke-PurviewAuthRestMethod { $reply }
            $request = @{
                Session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                AuthState = @{}
                SelectedMethod = 'PhoneAppNotification'
                Headers = @{}
            }
            $uri = 'https://login.microsoftonline.com/fixture'
            foreach ($flag in 'false', "true`0", @($true), 'bad') {
                $reply = @{ Success = $flag; ErrCode = 1 }
                { Invoke-PurviewSasBeginAuth @request -BeginAuthUri $uri } | Should -Throw -ExpectedMessage '*BeginAuth failed*'
                $request.AuthState.fSasEndAuthPostToGetSwitch = $flag
                $reply = @{ Success = $flag; ResultValue = 'Success' }
                { Invoke-PurviewSasPushNotificationPolling @request -BeginAuth @{} -EndAuthUri $uri -Deadline (Get-Date).AddMinutes(1) } |
                    Should -Throw -ExpectedMessage '*denied or failed*'
            }
            $reply = @{ Success = $false; ResultValue = 'AuthenticationPending'; Retry = "true`0" }
            { Invoke-PurviewSasPushNotificationPolling @request -BeginAuth @{} -EndAuthUri $uri -Deadline (Get-Date).AddSeconds(2) } |
                Should -Throw -ExpectedMessage '*Retry is false*'
            Should -Invoke Invoke-PurviewAuthRestMethod -ParameterFilter { $Method -eq 'Get' } -Exactly -Times 0
            $request.AuthState.fSasEndAuthPostToGetSwitch = 'true'
            $reply = @{ Success = 'true'; ResultValue = 'Success' }
            (Invoke-PurviewSasPushNotificationPolling @request -BeginAuth @{} -EndAuthUri $uri -Deadline (Get-Date).AddMinutes(1)).PollCount |
                Should -Be 1
            Should -Invoke Invoke-PurviewAuthRestMethod -ParameterFilter { $Method -eq 'Get' } -Exactly -Times 1
        }
    }
}
