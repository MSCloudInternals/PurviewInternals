function Open-PurviewSsoProfile {
    [CmdletBinding()]
    [OutputType([System.IO.FileStream])]
    param(
        [Parameter(Mandatory)][string]$Path,
        [switch]$ExistingOnly,
        [switch]$RequireMarker
    )

    $ErrorActionPreference = 'Stop'
    $marker = [IO.Path]::Combine($Path, '.purview-sso')
    if ($ExistingOnly -and -not [IO.File]::Exists($marker)) {
        if ($RequireMarker) { throw 'The retained SSO profile marker is missing.' }
        # Ordinary Browser profiles do not participate in SSO ownership.
        return
    }

    # Never adopt an existing populated browser directory. The marker also
    # serializes SSO launches through process cleanup. Chromium owns its locks.
    $directory = if ($ExistingOnly) {
        [IO.DirectoryInfo]::new($Path)
    }
    elseif ($IsWindows) {
        [IO.Directory]::CreateDirectory($Path)
    }
    else {
        [IO.Directory]::CreateDirectory($Path, [IO.UnixFileMode]'UserRead, UserWrite, UserExecute')
    }
    if ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw 'Linked SSO profile directory.'
    }
    if ($IsLinux -and ($RequireMarker -or -not $ExistingOnly) -and
        ([IO.File]::GetUnixFileMode($Path) -band [IO.UnixFileMode]'GroupRead, GroupWrite, GroupExecute, OtherRead, OtherWrite, OtherExecute')) {
        throw 'The dedicated SSO profile directory must be private.'
    }
    $mode = [IO.FileMode]::CreateNew
    if ($ExistingOnly -or [IO.File]::Exists($marker)) {
        $markerItem = Get-Item -LiteralPath $marker -Force -ErrorAction Stop
        if (($markerItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            (-not $IsWindows -and $markerItem.UnixStat.ItemType -ne 'File')) {
            throw 'The SSO marker must be a regular file.'
        }
        $mode = [IO.FileMode]::Open
    }
    elseif (@($directory.GetFileSystemInfos()).Count) {
        throw 'Unrecognized browser profile.'
    }

    foreach ($name in 'SingletonLock', 'SingletonSocket', 'lockfile', (Get-PurviewBrowserProfileDirectoryName)) {
        foreach ($entry in $directory.GetFileSystemInfos($name)) {
            if ($name -ne (Get-PurviewBrowserProfileDirectoryName) -or
                ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                throw 'Busy or linked SSO profile.'
            }
        }
    }
    return [IO.File]::Open($marker, $mode, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
}
