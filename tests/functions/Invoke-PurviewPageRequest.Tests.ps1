Describe 'Invoke-PurviewPageRequest' {
    It 'sends the supplied page headers without adding proxy defaults and parses JSON responses' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = New-Object Microsoft.PowerShell.Commands.WebRequestSession
            $script:purviewPortalConnection = [pscustomobject]@{
                TenantId             = '11111111-1111-1111-1111-111111111111'
                ClientVersion        = '1.0.2774.1'
                ClientPackageVersion = '1.1.722.14'
            }

            Mock Test-PurviewConnectionRefreshRequired { $false }
            Mock Update-PurviewConnectionSettings { $script:purviewPortalConnection }
            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    StatusCode = 200
                    Headers    = @{ 'Content-Type' = 'application/json' }
                    Content    = '{"status":"ok"}'
                }
            } -ParameterFilter {
                $Uri -eq 'https://purview.microsoft.com/apiproxy/cbill/LicenseUsage/E5TenantUsage?date=2026-05-30T00%3A00%3A00.000Z' -and
                $Headers['x-clientpage'] -eq 'licenseUsage@cbill' -and
                -not $Headers.ContainsKey('tenantid')
            }

            $response = Invoke-PurviewPageRequest -Method Get -Path '/apiproxy/cbill/LicenseUsage/E5TenantUsage?date=2026-05-30T00%3A00%3A00.000Z' -Headers @{
                'x-clientpage' = 'licenseUsage@cbill'
            }

            $response.status | Should -Be 'ok'
            Should -Invoke Invoke-WebRequest -Times 1 -Exactly
            Should -Invoke Update-PurviewConnectionSettings -Times 0 -Exactly
        }
    }

    It 'terminates Activity Explorer with redacted HTTP 400 diagnostics' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            Mock Test-PurviewConnectionRefreshRequired { $false }
            Mock Get-PurviewPortalRequestHeader { @{ 'request-id' = 'synthetic-private-request' } }
            Mock Invoke-WebRequest {
                $response = [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::BadRequest)
                try {
                    $response.Content = [System.Net.Http.StringContent]::new('synthetic-private-body')
                    $response.Content.Headers.ContentType = [System.Net.Http.Headers.MediaTypeHeaderValue]::Parse(
                        'Application/Problem+Json; profile="synthetic-private-media"'
                    )
                    $response.Headers.Add('X-MS-Request-ID', 'synthetic-private-request')
                    $response.Headers.Add('x-ms-correlation-id', 'synthetic-private-correlation')
                    $response.Headers.Add('x-unlisted', 'synthetic-private-header')
                    $exception = [Microsoft.PowerShell.Commands.HttpResponseException]::new('synthetic-private-message', $response)
                    $failure = [System.Management.Automation.ErrorRecord]::new($exception, 'WebFixture', 'InvalidOperation', $Uri)
                    $failure.ErrorDetails = [System.Management.Automation.ErrorDetails]::new('synthetic-private-details')
                    throw $failure
                }
                finally {
                    $response.Dispose()
                }
            }

            $before = [datetime]::UtcNow
            $completed = $false
            $failure = try {
                Search-PurviewActivityExplorer -TenantId 'synthetic-private-tenant' -WaterMark 'synthetic-private-watermark' -ErrorAction SilentlyContinue
                $completed = $true
            }
            catch { $_ }
            $after = [datetime]::UtcNow

            Should -Invoke Invoke-WebRequest -Times 1 -Exactly
            $completed | Should -BeFalse
            $failure | Should -BeOfType ([System.Management.Automation.ErrorRecord])
            $failure.FullyQualifiedErrorId | Should -Match '^PurviewPageRequestFailed(,|$)'
            $failure.Exception.Message | Should -BeExactly 'Purview page request failed for Post. HTTP 400.'
            $failure.Exception.InnerException | Should -BeNullOrEmpty
            $failure.TargetObject | Should -BeNullOrEmpty
            $failure.ErrorDetails | Should -BeNullOrEmpty
            $diagnostics = $failure.Exception.Data
            $diagnostics.Count | Should -Be 4
            $diagnostics.StatusCode | Should -BeOfType ([int])
            $diagnostics.StatusCode | Should -Be 400
            $diagnostics.ResponseMediaType | Should -BeExactly 'application/problem+json'
            $diagnostics.DispatchUtc | Should -BeOfType ([datetime])
            $diagnostics.DispatchUtc.Kind | Should -Be 'Utc'
            ($diagnostics.DispatchUtc -ge $before -and $diagnostics.DispatchUtc -le $after) | Should -BeTrue
            ($diagnostics.ResponseCorrelationHeaderNames -join ',') | Should -BeExactly 'x-ms-request-id,x-ms-correlation-id'
            ($failure | Out-String) | Should -Not -Match 'synthetic-private|x-unlisted'
            ($diagnostics | ConvertTo-Json -Compress) | Should -Not -Match 'synthetic-private|x-unlisted'
        }
    }

    It 'omits response diagnostics when the transport failure has no response' {
        InModuleScope PurviewInternals {
            Mock Invoke-WebRequest { throw [System.Net.Http.HttpRequestException]::new('synthetic-private-transport') }
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $failure = try {
                Invoke-PurviewPageRequest -Uri 'https://example.invalid/?secret=synthetic-private-url' -WebSession $session -RawResponse
            }
            catch { $_ }

            Should -Invoke Invoke-WebRequest -Times 1 -Exactly
            $failure.FullyQualifiedErrorId | Should -Match '^PurviewPageRequestFailed(,|$)'
            $failure.Exception.Message | Should -BeExactly 'Purview page request failed for Get.'
            $failure.Exception.Data.Keys | Should -Be 'DispatchUtc'
            $failure.Exception.Data.DispatchUtc.Kind | Should -Be 'Utc'
            $failure.Exception.InnerException | Should -BeNullOrEmpty
            ($failure | Out-String) | Should -Not -Match 'synthetic-private'
        }
    }

    It 'preserves HTTP 400 with <Case> content type' -ForEach @(
        @{ Case = 'unrecognized'; ContentTypes = @('application/vnd.synthetic-private+json'); Expected = 'other' }
        @{ Case = 'malformed'; ContentTypes = @('application/json; profile="synthetic-private'); Expected = 'other' }
        @{ Case = 'multiple'; ContentTypes = @('application/json', 'text/html'); Expected = 'other' }
        @{ Case = 'missing'; ContentTypes = @(); Expected = $null }
    ) {
        InModuleScope PurviewInternals -Parameters @{ ContentTypes = $ContentTypes; Expected = $Expected } {
            param($ContentTypes, $Expected)
            $fixtureResponse = [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::BadRequest)
            $failure = try {
                if ($ContentTypes.Count) {
                    $fixtureResponse.Content.Headers.TryAddWithoutValidation('Content-Type', [string[]]$ContentTypes) | Should -BeTrue
                }
                Mock Invoke-WebRequest {
                    throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('Synthetic failure', $fixtureResponse)
                }
                Invoke-PurviewPageRequest -Path '/fixture' -WebSession ([Microsoft.PowerShell.Commands.WebRequestSession]::new())
            }
            catch { $_ }
            finally { $fixtureResponse.Dispose() }

            $failure.FullyQualifiedErrorId | Should -Match '^PurviewPageRequestFailed(,|$)'
            $failure.Exception.Message | Should -BeExactly 'Purview page request failed for Get. HTTP 400.'
            $failure.Exception.Data.StatusCode | Should -Be 400
            $failure.Exception.Data.ResponseMediaType | Should -BeExactly $Expected
            $failure.Exception.Data.Contains('ResponseMediaType') | Should -Be ($null -ne $Expected)
            $failure.Exception.Data.ResponseCorrelationHeaderNames | Should -HaveCount 0
            ($failure.Exception.Data | ConvertTo-Json -Compress) | Should -Not -Match 'synthetic-private'
        }
    }

    It 'preserves <ErrorId> when ownership changes during a failing dispatch' -ForEach @(
        @{ Guard = 'purviewDisconnectEpoch'; ErrorId = 'PurviewPortalDisconnected' }
        @{ Guard = 'purviewConnectionRevision'; ErrorId = 'PurviewPortalConnectionChanged' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Guard = $Guard; ErrorId = $ErrorId } {
            param($Guard, $ErrorId)
            $originalGuard = Get-Variable -Name $Guard -Scope Script -ValueOnly -ErrorAction Ignore
            $originalSession = $script:purviewPortalSession
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            Mock Invoke-WebRequest {
                Set-Variable -Name $Guard -Scope Script -Value ([object]::new())
                throw [System.Net.Http.HttpRequestException]::new('Synthetic failure')
            }

            try {
                $failure = try {
                    Invoke-PurviewPageRequest -Path '/fixture' -SkipConnectionRefresh
                }
                catch { $_ }

                Should -Invoke Invoke-WebRequest -Times 1 -Exactly
                $failure.FullyQualifiedErrorId | Should -Be $ErrorId
                $failure.Exception.Message | Should -Match 'A request was already attempted'
                $failure.Exception.Data.Count | Should -Be 0
            }
            finally {
                Set-Variable -Name $Guard -Scope Script -Value $originalGuard
                $script:purviewPortalSession = $originalSession
            }
        }
    }
}
