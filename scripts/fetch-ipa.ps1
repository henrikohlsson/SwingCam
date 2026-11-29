<#
.SYNOPSIS
  Downloads SwingCam.ipa from the latest successful CI run on main to ./build/SwingCam.ipa.
.EXAMPLE
  .\scripts\fetch-ipa.ps1
#>
param(
    [string]$Repo = "henrikohlsson/SwingCam",
    [string]$Branch = "main"
)

$ErrorActionPreference = 'Stop'

$gh = (Get-Command gh -ErrorAction SilentlyContinue).Source
if (-not $gh) { $gh = "C:\Program Files\GitHub CLI\gh.exe" }
if (-not (Test-Path $gh)) { throw "GitHub CLI (gh) not found. Install it with: winget install GitHub.cli" }

$root = Split-Path -Parent $PSScriptRoot
$outDir = Join-Path $root 'build'
New-Item -ItemType Directory -Force $outDir | Out-Null

$run = & $gh run list --repo $Repo --workflow build.yml --branch $Branch --status success --limit 1 `
    --json databaseId,headSha,createdAt,displayTitle | ConvertFrom-Json
if (-not $run) { throw "No successful build found on '$Branch'." }
$run = $run[0]
Write-Host "Latest successful build: run $($run.databaseId), commit $($run.headSha.Substring(0,7)), $($run.createdAt)"
Write-Host "  $($run.displayTitle)"

$tmp = Join-Path $outDir "tmp-$($run.databaseId)"
if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp }
& $gh run download $run.databaseId --repo $Repo --name SwingCam-ipa --dir $tmp
if ($LASTEXITCODE -ne 0) { throw "Download failed (artifacts expire after 7 days; push or re-run the workflow)." }

$target = Join-Path $outDir 'SwingCam.ipa'
Move-Item -Force (Join-Path $tmp 'SwingCam.ipa') $target
Remove-Item -Recurse -Force $tmp

$size = [math]::Round((Get-Item $target).Length / 1MB, 2)
Write-Host "Saved $target ($size MB). Open Sideloadly and drag this file in."
