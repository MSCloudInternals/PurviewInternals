Describe 'Get-PurviewInformationBarrierPageHeader' {
    It 'maps each supported Information Barriers page to the live client page value' {
        InModuleScope PurviewInternals {
            $capturedClientPages = [System.Collections.Generic.List[string]]::new()

            Mock Get-PurviewPortalRequestHeader {
                param(
                    [string]$ClientPage
                )

                $capturedClientPages.Add($ClientPage) | Out-Null
                @{
                    'x-clientpage' = $ClientPage
                }
            }

            $overviewHeaders = Get-PurviewInformationBarrierPageHeader -RefererPath '/informationbarrier/overview'
            $segmentHeaders = Get-PurviewInformationBarrierPageHeader -RefererPath '/informationbarrier/segments'
            $policyHeaders = Get-PurviewInformationBarrierPageHeader -RefererPath '/informationbarrier/policies'
            $applicationHeaders = Get-PurviewInformationBarrierPageHeader -RefererPath '/informationbarrier/applications'

            $overviewHeaders['x-clientpage'] | Should -Be 'informationbarrieroverviewpurview@mip'
            $segmentHeaders['x-clientpage'] | Should -Be 'informationbarriersegmentspurview@mip'
            $policyHeaders['x-clientpage'] | Should -Be 'informationbarrierpoliciespurview@mip'
            $applicationHeaders['x-clientpage'] | Should -Be 'informationbarrierapplicationspurview@mip'
            $capturedClientPages | Should -Be @(
                'informationbarrieroverviewpurview@mip',
                'informationbarriersegmentspurview@mip',
                'informationbarrierpoliciespurview@mip',
                'informationbarrierapplicationspurview@mip'
            )
        }
    }

    It 'rejects unsupported Information Barriers page paths' {
        InModuleScope PurviewInternals {
            { Get-PurviewInformationBarrierPageHeader -RefererPath '/informationbarrier/unknown' } | Should -Throw 'Unsupported Information Barriers referer path: /informationbarrier/unknown'
        }
    }
}
