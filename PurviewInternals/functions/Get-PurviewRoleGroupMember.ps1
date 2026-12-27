function Get-PurviewRoleGroupMember {
    <#
    .SYNOPSIS
    Lists the members of a Purview role group.

    .DESCRIPTION
    Runs Get-RoleGroupMember through the Purview Admin API for the specified role group.

    .PARAMETER Identity
    The name or identifier of the role group.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape.

    .EXAMPLE
    Get-PurviewRoleGroupMember -Identity 'Compliance Administrator'

    Lists members of the specified role group.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipelineByPropertyName)]
        [Alias('Name', 'Guid', 'ImmutableId', 'Id')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [string]$TenantId,

        [switch]$Raw
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Identity)) {
            throw 'Specify a nonblank role group identity.'
        }

        $request = @{
            CmdletName        = 'Get-RoleGroupMember'
            Parameters        = @{ Identity = $Identity }
            RefererPath       = '/settings/purviewpermissions'
            ClientPage        = 'purviewpermissions@permission'
            TenantId          = $TenantId
            PreserveJsonArray = $true
            AdditionalHeaders = @{
                'x-clientpkgversion' = '1.1.722.14'
                'x-servicetype'      = 'Ucc'
            }
        }
        $response = Invoke-PurviewAdminApiCommand @request
        if (Test-PurviewComplianceAdminError -Response $response) {
            throw 'Purview reported that Get-RoleGroupMember failed.'
        }

        # Validate the whole payload before emitting any records.
        $records = @(Get-PurviewComplianceAdminRecord -Response $response -ResourceIdProperty 'RoleGroupId', 'RoleId')
        if ($Raw) {
            if ($response -is [array]) {
                ,$response
            }
            else {
                $response
            }
        }
        else {
            $records
        }
    }
}
