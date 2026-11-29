<#
.SYNOPSIS
  Builds and tests the SwingCore package on Windows.
.DESCRIPTION
  Reloads machine/user environment variables first, so it also works in shells
  that were opened before the Swift toolchain was installed (SDKROOT, Path).
#>
$ErrorActionPreference = 'Stop'

foreach ($scope in 'Machine', 'User') {
    [Environment]::GetEnvironmentVariables($scope).GetEnumerator() |
        Where-Object { $_.Key -ne 'Path' } |
        ForEach-Object { Set-Item "env:$($_.Key)" $_.Value }
}
$env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' +
            [Environment]::GetEnvironmentVariable('Path', 'User')

$package = Join-Path (Split-Path -Parent $PSScriptRoot) 'SwingCore'
swift test --package-path $package
exit $LASTEXITCODE
