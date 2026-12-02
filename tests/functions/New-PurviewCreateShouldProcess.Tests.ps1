Describe 'Purview create command ShouldProcess' {
    It '<Create> skips the write and readback on WhatIf' -ForEach @(
        @{
            Create = 'New-PurviewAdaptiveScope'
            Read = 'Get-PurviewAdaptiveScope'
            Arguments = @('Research', "Department -eq 'Research'")
        }
        @{
            Create = 'New-PurviewInformationBarrierPolicy'
            Read = 'Get-PurviewInformationBarrierPolicy'
            Arguments = @('Research', 'ResearchSegment', @('HumanResources'))
        }
        @{
            Create = 'New-PurviewInformationBarrierSegment'
            Read = 'Get-PurviewInformationBarrierSegment'
            Arguments = @('Research', "Department -eq 'Research'")
        }
    ) {
        Mock Invoke-PurviewAdminApiCommand {} -ModuleName PurviewInternals
        Mock $Read { [pscustomobject]@{ Name = 'Research' } } -ModuleName PurviewInternals

        $result = @(& $Create @Arguments -WhatIf -PassThru)

        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 0
        Should -Invoke $Read -ModuleName PurviewInternals -Exactly -Times 0
        $result.Count | Should -Be 0
    }
}
