Describe 'Get-PurviewDevicePackage descriptor validation' {
    BeforeEach {
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{} } -ParameterFilter { $Page -eq 'DevicePackage' }
    }

    It 'rejects <Shape> with a sanitized terminating error' -ForEach @(
        @{ Shape = 'an empty response'; Descriptor = '' }
        @{ Shape = 'a blank response'; Descriptor = ' ' }
        @{ Shape = 'a non-string response'; Descriptor = 42 }
        @{ Shape = 'a response without separators'; Descriptor = 'synthetic-private-value' }
        @{ Shape = 'a direct non-web URI'; Descriptor = 'ftp://example.test/package' }
        @{ Shape = 'a direct URI with credentials'; Descriptor = 'https://user:synthetic-private-value@example.test/package' }
        @{ Shape = 'a direct URI with unescaped whitespace'; Descriptor = 'https://example.test/pack age' }
        @{ Shape = 'a direct URI with a control character'; Descriptor = "https://example.test/package`t" }
        @{ Shape = 'a descriptor with one separator'; Descriptor = 'https://example.test/package;synthetic-private-value' }
        @{ Shape = 'a missing URL'; Descriptor = ';05/30/2026 07:24:29;1001' }
        @{ Shape = 'a relative URL'; Descriptor = 'synthetic-private-value;05/30/2026 07:24:29;1001' }
        @{ Shape = 'a non-web URI'; Descriptor = 'file:///synthetic-private-value;05/30/2026 07:24:29;1001' }
        @{ Shape = 'a malformed URL'; Descriptor = 'https://[synthetic-private-value;05/30/2026 07:24:29;1001' }
        @{ Shape = 'an empty timestamp'; Descriptor = 'https://example.test/?token=synthetic-private-value;;1001' }
        @{ Shape = 'an invalid timestamp'; Descriptor = 'https://example.test/;synthetic-private-value;1001' }
        @{ Shape = 'an empty token kind'; Descriptor = 'https://example.test/?token=synthetic-private-value;05/30/2026 07:24:29;' }
        @{ Shape = 'an invalid token kind'; Descriptor = 'https://example.test/;05/30/2026 07:24:29;synthetic-private-value' }
        @{ Shape = 'an overflowing token kind'; Descriptor = 'https://example.test/?token=synthetic-private-value;05/30/2026 07:24:29;2147483648' }
    ) {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { $Descriptor }

        $failure = { Get-PurviewDevicePackage } | Should -Throw '*unrecognized package descriptor*' -PassThru
        $failure.Exception.Message | Should -Not -Match 'synthetic-private-value'
        $failure.Exception.InnerException | Should -BeNullOrEmpty
    }

    It 'preserves semicolons inside the download URL and returns typed metadata' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            'https://example.test/package?token=part;part;05/30/2026 07:24:29;1001'
        }

        $package = Get-PurviewDevicePackage
        $display = $package | Out-String
        $display | Should -Match 'PackageType'
        $display | Should -Not -Match 'example\.test|part;part'
        $package.DownloadUri.AbsoluteUri | Should -BeExactly 'https://example.test/package?token=part;part'
        $package.GeneratedAt | Should -Be ([datetime]'2026-05-30T07:24:29')
        $package.DownloadTokenKind | Should -Be 1001
        $package.Raw | Should -BeExactly 'https://example.test/package?token=part;part;05/30/2026 07:24:29;1001'
    }
}

Describe 'Get-PurviewDevicePackage HTTP response shape' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:previousDevicePackageSession = $script:purviewPortalSession
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
        }
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{} } -ParameterFilter { $Page -eq 'DevicePackage' }
        Mock Test-PurviewConnectionRefreshRequired -ModuleName PurviewInternals { $false }
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            $content = switch -Wildcard ($Uri) {
                '*packageType=?&mgmtTool=4' { '["https://example.test/?token=synthetic-private-value;05/30/2026 07:24:29;1001"]' }
                default { throw 'Unexpected device package request.' }
            }
            [pscustomobject]@{
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = $content
            }
        }
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:previousDevicePackageSession
            Remove-Variable previousDevicePackageSession -Scope Script
        }
    }

    It 'rejects a singleton descriptor array on the <PackageType> route' -ForEach @(
        @{ PackageType = 'Onboarding'; WireType = 0 }
        @{ PackageType = 'Offboarding'; WireType = 1 }
    ) {
        $failure = { Get-PurviewDevicePackage -PackageType $PackageType } |
            Should -Throw '*unrecognized package descriptor*' -PassThru

        $failure.Exception.Message | Should -Not -Match 'synthetic-private-value'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Uri -like "*packageType=$WireType&mgmtTool=4"
        }
    }

    It 'accepts a scalar <ContentType> descriptor on the <PackageType> route' -ForEach @(
        @{ PackageType = 'Onboarding'; ContentType = 'application/json'; Body = '"https://example.test/package;05/30/2026 07:24:29;1001"' }
        @{ PackageType = 'Offboarding'; ContentType = 'text/plain'; Body = 'https://example.test/package;05/30/2026 07:24:29;1001' }
    ) {
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            [pscustomobject]@{
                Headers = @{ 'Content-Type' = $ContentType }
                Content = $Body
            }
        }

        $package = Get-PurviewDevicePackage -PackageType $PackageType
        $package.PackageType | Should -Be $PackageType
        $package.DownloadUri.AbsoluteUri | Should -BeExactly 'https://example.test/package'
        $package.GeneratedAt | Should -Be ([datetime]'2026-05-30T07:24:29')
        $package.DownloadTokenKind | Should -Be 1001
    }

    It 'accepts a direct HTTPS download URI on the <PackageType> route' -ForEach @(
        @{ PackageType = 'Onboarding'; WireType = 0 }
        @{ PackageType = 'Offboarding'; WireType = 1 }
    ) {
        $downloadUrl = 'https://example.test/Dlp/Packagedownload?token=synthetic-private-value'
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            [pscustomobject]@{
                Headers = @{ 'Content-Type' = 'text/plain' }
                Content = $downloadUrl
            }
        }

        $package = Get-PurviewDevicePackage -PackageType $PackageType
        $package.PSObject.TypeNames[0] | Should -BeExactly 'PurviewPortal.DevicePackage'
        $package.PackageType | Should -BeExactly $PackageType
        $package.DownloadUri | Should -BeOfType ([uri])
        $package.DownloadUri.AbsoluteUri | Should -BeExactly $downloadUrl
        ($null -eq $package.GeneratedAt) | Should -BeTrue
        ($null -eq $package.DownloadTokenKind) | Should -BeTrue
        $package.Raw | Should -BeExactly $downloadUrl
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Uri -like "*packageType=$WireType&mgmtTool=4"
        }
    }
}
