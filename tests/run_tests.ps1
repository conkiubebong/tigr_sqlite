# Runs every test of tigr_sqlite from a clean checkout:
#   1. tests/test_api.tg     API behaviour on the native Windows/Linux host; -Linux adds WSL on Windows
#   2. tests/diff/run_diff.ps1   differential scenarios against rusqlite and modernc.org/sqlite, from the
#                                committed golden outputs (needs neither cargo nor go)
# Usage: pwsh -NoProfile -File tests/run_tests.ps1 [-Linux] [-Daomai <path>]
# Exit status 0 when everything passes.
param([switch]$Linux, [string]$Daomai = 'daomai')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$work = Join-Path ([IO.Path]::GetTempPath()) ('tigr_sqlite_tests-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $work | Out-Null
$nativeLinux = $env:OS -ne 'Windows_NT'
$failed = 0

function To-Wsl($p) { '/mnt/' + $p.Substring(0, 1).ToLower() + $p.Substring(2).Replace('\', '/') }

# 1a. API test on the current host, with the documented Linux selector.
$exe = Join-Path $work 'api.exe'
$apiSource = Join-Path $PSScriptRoot 'test_api.tg'
$targetArgs = @()
if ($nativeLinux) {
  $hostStage = Join-Path $work 'host-stage'; New-Item -ItemType Directory $hostStage | Out-Null
  Copy-Item $apiSource $hostStage
  Copy-Item (Join-Path $PSScriptRoot 'linux/sqlite_sys.tg') $hostStage
  $apiSource = Join-Path $hostStage 'test_api.tg'
  $targetArgs = @('--target', 'linux-x64')
}
& $Daomai build $apiSource -o $exe --path $root @targetArgs
if ($LASTEXITCODE -ne 0) { Write-Host 'FAIL build of test_api.tg'; exit 1 }
$run = Join-Path $work 'run-win'; New-Item -ItemType Directory $run | Out-Null
Push-Location $run; $o = & $exe; $rc = $LASTEXITCODE; Pop-Location
$hostLabel = if ($nativeLinux) { 'linux' } else { 'windows' }
$o | ForEach-Object { Write-Host "  ${hostLabel}: $_" }
if ($rc -ne 0 -or ($o -notcontains 'PASS')) { $failed++ }

# 1b. API test, Linux
if ($Linux -and -not $nativeLinux) {
  $stage = Join-Path $work 'stage'; New-Item -ItemType Directory $stage | Out-Null
  Copy-Item (Join-Path $PSScriptRoot 'test_api.tg') $stage
  Copy-Item (Join-Path $PSScriptRoot 'linux\sqlite_sys.tg') $stage
  & $Daomai build (Join-Path $stage 'test_api.tg') -o (Join-Path $stage 'api') --path $root --target linux-x64
  if ($LASTEXITCODE -ne 0) { Write-Host 'FAIL linux build of test_api.tg'; exit 1 }
  $sh = "set -e`nd=`$(mktemp -d)`ncp '$(To-Wsl $stage)/api' `$d/api`nchmod +x `$d/api`ncd `$d`n./api > '$(To-Wsl $work)/linux.out'`n"
  [IO.File]::WriteAllText((Join-Path $work 'linux.sh'), $sh)
  wsl -d Debian -- sh "$(To-Wsl $work)/linux.sh"
  $linuxExit = $LASTEXITCODE
  $o = [IO.File]::ReadAllLines((Join-Path $work 'linux.out'))
  $o | ForEach-Object { Write-Host "  linux:   $_" }
  if ($linuxExit -ne 0 -or $o -notcontains 'PASS') { $failed++ }
}

# 1c. Inline parameter lists must not leak. --mem-stats counts objects on Windows.
if (-not $nativeLinux) {
  $leak = Join-Path $work 'leak_params.exe'
  & $Daomai build (Join-Path $PSScriptRoot 'leak_params.tg') -o $leak --path $root --mem-stats
  if ($LASTEXITCODE -ne 0) { Write-Host 'FAIL build of leak_params.tg'; exit 1 }
  $o = @(cmd /c "`"$leak`" 2>&1")
  $o | ForEach-Object { Write-Host "  leak:    $_" }
  if ($LASTEXITCODE -ne 0 -or -not ($o -match ' live=0 ')) { $failed++ }
}

# 2. differential scenarios
$args2 = @{Daomai = $Daomai}
if ($Linux -and -not $nativeLinux) { $args2.Linux = $true }
& (Join-Path $PSScriptRoot 'diff/run_diff.ps1') @args2
if ($LASTEXITCODE -ne 0) { $failed++ }

if ($failed -gt 0) { Write-Host "$failed test group(s) failed"; exit 1 }
Write-Host 'all tests passed'
Write-Host "artifacts=$work"
