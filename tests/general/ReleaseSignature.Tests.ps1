Describe 'Purview release signature verification' -Skip:(-not $IsWindows) {
    BeforeAll {
        $verifier = Join-Path $PSScriptRoot '../../build/Confirm-PurviewReleaseSignature.ps1'
        $subject = 'CN=Offline test publisher'
        $profileEku = '1.3.6.1.4.1.311.97.1.2.3.4'
    }

    BeforeEach {
        $modulePath = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        $null = New-Item -Path (Join-Path $modulePath 'nested') -ItemType Directory -Force
        Set-Content -LiteralPath (Join-Path $modulePath 'PurviewInternals.psd1') -Value '@{}'
        Set-Content -LiteralPath (Join-Path $modulePath 'PurviewInternals.psm1') -Value '# Module'
        Set-Content -LiteralPath (Join-Path $modulePath 'nested/Formats.ps1xml') -Value '<Configuration />'
        Set-Content -LiteralPath (Join-Path $modulePath 'README.md') -Value '# Documentation'
    }

    It 'rejects an unsigned module using Windows Authenticode' {
        { & $verifier -ModulePath $modulePath -ExpectedSubject $subject -ExpectedProfileEku $profileEku } |
            Should -Throw '*Status: NotSigned*'
    }

    It 'rejects a missing module entry point' {
        Remove-Item -LiteralPath (Join-Path $modulePath 'PurviewInternals.psm1')
        { & $verifier -ModulePath $modulePath -ExpectedSubject $subject -ExpectedProfileEku $profileEku } |
            Should -Throw '*missing PurviewInternals.psm1*'
    }

    Context 'with simulated Authenticode verification results' {
        BeforeEach {
            $script:signature = @{
                Status = 'Valid'
                SignatureType = 'Authenticode'
                TimeStamperCertificate = @{ Subject = 'CN=Offline test timestamper' }
                SignerCertificate = @{
                    Subject = $subject
                    Extensions = @{
                        '2.5.29.37' = @{ EnhancedKeyUsages = @(@{ Value = $profileEku }) }
                    }
                }
            }
            Mock Get-AuthenticodeSignature { $script:signature }
        }

        It 'verifies the manifest, module and nested format file' {
            & $verifier -ModulePath $modulePath -ExpectedSubject $subject -ExpectedProfileEku $profileEku
            Should -Invoke Get-AuthenticodeSignature -Exactly 3
            Should -Invoke Get-AuthenticodeSignature -Exactly 1 -ParameterFilter { $LiteralPath -like '*Formats.ps1xml' }
        }

        It 'rejects <reason>' -ForEach @(
            @{ reason = 'a hash mismatch'; field = 'Status'; value = 'HashMismatch'; message = '*Status: HashMismatch*' }
            @{ reason = 'a catalog signature'; field = 'SignatureType'; value = 'Catalog'; message = '*valid embedded Authenticode signature*' }
            @{ reason = 'a missing timestamp'; field = 'TimeStamperCertificate'; value = $null; message = '*Missing Authenticode timestamp*' }
        ) {
            $script:signature[$field] = $value
            { & $verifier -ModulePath $modulePath -ExpectedSubject $subject -ExpectedProfileEku $profileEku } |
                Should -Throw $message
        }

        It 'rejects the wrong publisher' {
            $script:signature.SignerCertificate.Subject = 'CN=Another publisher'
            { & $verifier -ModulePath $modulePath -ExpectedSubject $subject -ExpectedProfileEku $profileEku } |
                Should -Throw '*Unexpected Authenticode signer*'
        }

        It 'rejects the wrong profile EKU' {
            $script:signature.SignerCertificate.Extensions['2.5.29.37'].EnhancedKeyUsages[0].Value = '1.3.6.1.4.1.311.97.4.3.2.1'
            { & $verifier -ModulePath $modulePath -ExpectedSubject $subject -ExpectedProfileEku $profileEku } |
                Should -Throw '*Unexpected Artifact Signing certificate profile*'
        }
    }
}
