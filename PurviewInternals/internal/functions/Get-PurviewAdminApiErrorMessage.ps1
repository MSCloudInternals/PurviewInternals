function Get-PurviewAdminApiErrorMessage {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [object]$Response
    )

    if ($null -eq $Response) {
        return $null
    }

    if (-not [string]::IsNullOrWhiteSpace([string]$Response.error.message) -or
        -not [string]::IsNullOrWhiteSpace([string]$Response.error.code)) {
        return 'Purview reported an OData error.'
    }

    if ($Response.PSObject.Properties.Name -contains 'ErrorData' -and $null -ne $Response.ErrorData) {
        if ($Response.ErrorData.PSObject.Properties.Name -contains 'ErrorMessage' -and -not [string]::IsNullOrWhiteSpace([string]$Response.ErrorData.ErrorMessage)) {
            return [string]$Response.ErrorData.ErrorMessage
        }

        if (-not [string]::IsNullOrWhiteSpace([string]$Response.ErrorData)) {
            return [string]$Response.ErrorData
        }
    }

    if ($Response.PSObject.Properties.Name -contains 'ErrorMessage' -and -not [string]::IsNullOrWhiteSpace([string]$Response.ErrorMessage)) {
        return [string]$Response.ErrorMessage
    }

    if ($Response.PSObject.Properties.Name -contains 'Message' -and
        $Response.PSObject.Properties.Name -contains 'ResultStatus' -and
        -not [string]::IsNullOrWhiteSpace([string]$Response.Message) -and
        [string]$Response.ResultStatus -notin @('Success', 'Succeeded', 'Ok')) {
        return [string]$Response.Message
    }

    return $null
}
