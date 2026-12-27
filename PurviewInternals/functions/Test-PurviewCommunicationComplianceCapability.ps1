function Test-PurviewCommunicationComplianceCapability {
    <#
    .SYNOPSIS
    Checks Communication Compliance capability for the current operator.

    .EXAMPLE
    Test-PurviewCommunicationComplianceCapability

    Reports Communication Compliance capability for the connected account.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$Alias = 'CommunicationCompliance',

        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'CommunicationCompliance' -TenantId $TenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'TestCommunicationComplianceCapability' -Headers $headers -TenantId $TenantId -Body ([ordered]@{
            CBACAlias = $Alias
        }) -PreserveJsonArray
    Assert-PurviewCommunicationResponse -Response $response

    return [pscustomobject][ordered]@{
        Alias          = [string]$response.CBACAlias
        CheckResult    = $true -eq (ConvertFrom-PurviewBooleanValue $response.CBACCheckResult)
        CheckAll       = $true -eq (ConvertFrom-PurviewBooleanValue $response.CheckAll)
        ResultDetails  = [string]$response.ResultDetails
        DiagnosticInfo = [string]$response.CBACCheckDiagnosticInfo
        Capabilities   = @($response.Capabilities)
        Raw            = $response
    }
}
