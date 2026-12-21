Describe 'Get-PurviewDlpEdmSchema' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:previousFindSession = $script:purviewPortalSession
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
        }
        Mock Get-PurviewConnection -ModuleName PurviewInternals { [pscustomobject]@{ TenantId = 'fixture-tenant' } }
        Mock Test-PurviewConnectionRefreshRequired -ModuleName PurviewInternals { $false }
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            [pscustomobject]@{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"ResultData":' + $ValueJson + ',"LastPage":false,"RecordCount":7,"ResultCode":73,"ErrorData":{"ErrorMessage":"fixture"},"Extension":[]}'
            }
        }
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:previousFindSession
            Remove-Variable previousFindSession -Scope Script
        }
    }

    It 'preserves an opaque ResultData value of <ValueJson> and reads only once' -ForEach @(
        @{ ValueJson = 'null' }
        @{ ValueJson = '[]' }
        @{ ValueJson = '[null]' }
        @{ ValueJson = '[{"Fixture":true}]' }
        @{ ValueJson = '{"Fixture":[]}' }
        @{ ValueJson = '"{}"'}
        @{ ValueJson = 'false' }
    ) {
        $result = @(Get-PurviewDlpEdmSchema -Raw)
        $result | Should -HaveCount 1
        ConvertTo-Json -InputObject $result[0].ResultData -Compress | Should -BeExactly $ValueJson
        $result[0].LastPage | Should -BeFalse
        $result[0].RecordCount | Should -Be 7
        $result[0].ResultCode | Should -Be 73
        $result[0].ErrorData.ErrorMessage | Should -BeExactly 'fixture'
        $result[0].Extension -is [array] | Should -BeTrue
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Method -eq 'GET' -and $null -eq $Body -and
                $Uri -ceq 'https://purview.microsoft.com/apiproxy/di/find/DlpEdmSchema?tenantId=fixture-tenant' -and
                $Headers['x-tid'] -eq 'fixture-tenant'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }
}
