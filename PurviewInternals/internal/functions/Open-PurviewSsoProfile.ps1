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
    $mode = [IO.FileMode]::CreateNew
    if ($ExistingOnly -or [IO.File]::Exists($marker)) {
        if ([IO.File]::GetAttributes($marker) -band [IO.FileAttributes]::ReparsePoint) {
            throw 'Linked SSO marker.'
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
