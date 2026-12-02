Describe 'Get-PurviewDevicePackage descriptor validation' {
    BeforeEach {
        Mock Get-PurviewDevicePackagePageHeader -ModuleName PurviewInternals { @{} }
    }

    It 'rejects <Shape> with a sanitized terminating error' -ForEach @(
        @{ Shape = 'an empty response'; Descriptor = '' }
        @{ Shape = 'a response without separators'; Descriptor = 'synthetic-private-value' }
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
        $package.DownloadUri.AbsoluteUri | Should -BeExactly 'https://example.test/package?token=part;part'
        $package.GeneratedAt | Should -Be ([datetime]'2026-05-30T07:24:29')
        $package.DownloadTokenKind | Should -Be 1001
        $package.Raw | Should -BeExactly 'https://example.test/package?token=part;part;05/30/2026 07:24:29;1001'
    }
}
