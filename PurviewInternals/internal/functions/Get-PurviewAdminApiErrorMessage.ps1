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

    if ($Response -is [string]) {
        if (-not $Response.TrimStart().StartsWith('{')) {
            return $null
        }

        try {
            $parsed = ConvertFrom-Json -InputObject $Response -Depth 20 -ErrorAction SilentlyContinue -ErrorVariable parseErrors
        }
        catch {
            Remove-PurviewRequestErrorRecord -Record $_
            return $null
        }
        finally {
            foreach ($parseError in $parseErrors) {
                Remove-PurviewRequestErrorRecord -Record $parseError
            }
        }

        if ((Get-PurviewAdminApiErrorMessage -Response $parsed) -or $parsed.ResultStatus -in 'Failed', 'Failure', 'Error') {
            return 'Purview reported an error in an Admin API text response.'
        }
        return $null
    }

    if (-not [string]::IsNullOrWhiteSpace([string]$Response.error.message) -or
        -not [string]::IsNullOrWhiteSpace([string]$Response.error.code)) {
        return 'Purview reported an OData error.'
    }

    if ($Response.value -is [System.Collections.IList]) {
        foreach ($record in $Response.value) {
            $errorData = $record.ErrorData
            $hasErrorData = if ($errorData -is [System.Collections.ICollection]) {
                $errorData.Count -gt 0
            }
            elseif ($null -ne $errorData -and $errorData.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject]) {
                @($errorData.PSObject.Properties).Count -gt 0
            }
            else {
                -not [string]::IsNullOrWhiteSpace([string]$errorData)
            }
            if ($record.ResultStatus -in 'Failed', 'Failure', 'Error' -or
                -not [string]::IsNullOrWhiteSpace([string]$record.ErrorMessage) -or $hasErrorData) {
                return 'Purview reported an error in an Admin API result.'
            }
        }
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
