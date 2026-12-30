Describe 'Get-PurviewMipSavedQuery' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:previousFindSession = $script:purviewPortalSession
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession.Cookies.SetCookies([uri]'https://purview.microsoft.com', 'XSRF-TOKEN=synthetic; Path=/')
        }
        Mock Get-PurviewConnection -ModuleName PurviewInternals { [pscustomobject]@{ TenantId = '11111111-1111-1111-1111-111111111111' } }
        Mock Test-PurviewConnectionRefreshRequired -ModuleName PurviewInternals { $false }
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            $errorData = if ($null -ne $ValueJson) { '{"ErrorMessage":"fixture"}' } else { 'null' }
            [pscustomobject]@{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"ResultData":' + ($ValueJson ?? 'null') + ',"LastPage":false,"RecordCount":7,"ResultCode":73,"ErrorData":' + $errorData + ',"Extension":[]}'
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

    It 'rejects a saved-query route without its tenant before dispatch' {
        Mock Get-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{ surface = 'Proxy'; method = 'GET'; path = '/di/find/MIPSavedQuery' }
        }
        { Get-PurviewMipSavedQuery } | Should -Throw '*Unexpected Content Explorer saved-query route*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'keeps the native page failure message' {
        Mock Invoke-WebRequest -ModuleName PurviewInternals { throw 'private-fixture' }
        $failure = { Get-PurviewMipSavedQuery } | Should -Throw -PassThru
        $failure.Exception.Message | Should -BeExactly 'Purview page request failed for Get.'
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
        $expectedSession = InModuleScope PurviewInternals { $script:purviewPortalSession }
        $result = @(Get-PurviewMipSavedQuery -Raw)
        $result | Should -HaveCount 1
        ConvertTo-Json -InputObject $result[0].ResultData -Compress | Should -BeExactly $ValueJson
        $result[0].LastPage | Should -BeFalse
        $result[0].RecordCount | Should -Be 7
        $result[0].ResultCode | Should -Be 73
        $result[0].ErrorData.ErrorMessage | Should -BeExactly 'fixture'
        $result[0].Extension -is [array] | Should -BeTrue
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Method -eq 'GET' -and $null -eq $Body -and
                $Uri -ceq 'https://purview.microsoft.com/apiproxy/di/find/MIPSavedQuery?PageSize=100&Filter=OrganizationalUnitRoot%20eq%2011111111-1111-1111-1111-111111111111%20and%20FeatureName%20eq%20%27ContentExplorer%27&tenantId=11111111-1111-1111-1111-111111111111' -and
                [object]::ReferenceEquals($WebSession, $expectedSession) -and
                $Headers['x-clientpage'] -ceq 'dataclassificationcontentexplorer@mip' -and
                $Headers['x-tid'] -eq '11111111-1111-1111-1111-111111111111'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'uses the same explicit tenant in the default filter, query and header' {
        $null = Get-PurviewMipSavedQuery -TenantId '22222222-2222-2222-2222-222222222222' -PageSize 8
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Uri -ceq 'https://purview.microsoft.com/apiproxy/di/find/MIPSavedQuery?PageSize=8&Filter=OrganizationalUnitRoot%20eq%2022222222-2222-2222-2222-222222222222%20and%20FeatureName%20eq%20%27ContentExplorer%27&tenantId=22222222-2222-2222-2222-222222222222' -and
            $Headers['x-tid'] -eq '22222222-2222-2222-2222-222222222222'
        }
    }

    It 'does not fall back to an unfiltered request without a usable resource tenant' {
        Mock Get-PurviewConnection -ModuleName PurviewInternals { $null }
        { Get-PurviewMipSavedQuery } | Should -Throw '*resource tenant GUID*'
        { Get-PurviewMipSavedQuery -TenantId 'not-a-guid' } | Should -Throw '*resource tenant GUID*'
        { Get-PurviewMipSavedQuery -TenantId ([guid]::Empty.ToString()) } | Should -Throw '*resource tenant GUID*'
        { Get-PurviewMipSavedQuery -Filter ' ' } | Should -Throw
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'encodes optional inputs for a single request with the explicit tenant' {
        $null = Get-PurviewMipSavedQuery -TenantId 'explicit-tenant' -PageSize 1 -Filter "Name eq 'A&B#C+%'"
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Uri -ceq 'https://purview.microsoft.com/apiproxy/di/find/MIPSavedQuery?PageSize=1&Filter=Name%20eq%20%27A%26B%23C%2B%25%27&tenantId=explicit-tenant' -and
                $Headers['x-tid'] -eq 'explicit-tenant'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }
}

Describe 'Saved query native page context on localhost' {
    BeforeAll { . "$PSScriptRoot/../assets/ContentExplorerWire.ps1" }

    It 'scopes the native GET to one tenant and restores defaults (failure=<Fail>)' -ForEach @(
        @{ Fail = $false }
        @{ Fail = $true }
    ) {
        $wire = Test-ContentExplorerWire -Operation SavedQuery -Fail:$Fail
        $wire.Line | Should -BeExactly 'GET /apiproxy/di/find/MIPSavedQuery?PageSize=100&Filter=OrganizationalUnitRoot%20eq%2011111111-1111-1111-1111-111111111111%20and%20FeatureName%20eq%20%27ContentExplorer%27&tenantId=11111111-1111-1111-1111-111111111111 HTTP/1.1'
        $wire.Body | Should -BeExactly ''
    }
}
