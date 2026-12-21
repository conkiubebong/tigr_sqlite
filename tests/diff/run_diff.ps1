# Differential test: runs scenario.txt through native tigr_sqlite and compares recorded rusqlite and
# modernc.org/sqlite, and compares the three result streams.
#   -Regen     rebuild the Rust and Go runners and rewrite tests/diff/expected/{rusqlite,modernc}.out
#   -Linux     also build the Tigr runner for linux-x64 and run it in WSL (distro Debian)
# Without -Regen only the Tigr runner is built and run; it is compared with the committed golden
# files, so the test needs neither cargo nor go. Exit status 0 when every comparison passes.
param([switch]$Regen, [switch]$Linux, [string[]]$Scenarios = @('scenario', 'router_store'), [string]$Daomai = 'daomai')
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$root = Split-Path -Parent (Split-Path -Parent $here)
$expected = Join-Path $here 'expected'
$work = Join-Path ([IO.Path]::GetTempPath()) ('tigr_sqlite_diff-' + [guid]::NewGuid().ToString('N'))
$nativeLinux = $env:OS -ne 'Windows_NT'
New-Item -ItemType Directory -Force $expected | Out-Null

function New-WorkDir($name) {
  $w = Join-Path $work $name
  New-Item -ItemType Directory $w | Out-Null
  [IO.File]::WriteAllText((Join-Path $w 'notadb.bin'), ("this is not a sqlite database file`n" * 10))
  return $w
}
function Run-In($dir, $exe, $argList, $outFile) {
  Push-Location $dir
  try {
    & $exe @argList | Out-File -FilePath $outFile -Encoding utf8
    if ($LASTEXITCODE -ne 0) { throw "runner exited $LASTEXITCODE; see $outFile" }
  } finally { Pop-Location }
}
function To-Wsl($p) { '/mnt/' + $p.Substring(0,1).ToLower() + $p.Substring(2).Replace('\','/') }
# error messages: rusqlite adds the path to 'unable to open database file'; nothing else may differ
function Compare-Messages($name, $a, $b) {
  $ma = @($a | Where-Object { $_ -like 'MSG *' }); $mb = @($b | Where-Object { $_ -like 'MSG *' })
  $n = 0; $bad = 0
  for ($i = 0; $i -lt $ma.Count; $i++) {
    if ($i -ge $mb.Count) { $bad++; continue }
    $n++
    if ($ma[$i] -ne $mb[$i]) {
      $x = [Text.Encoding]::UTF8.GetString([byte[]](0..(($ma[$i].Length - 4) / 2 - 1) | ForEach-Object { [Convert]::ToByte($ma[$i].Substring(4 + 2 * $_, 2), 16) }))
      if ($x -like 'unable to open database file: *') { continue }
      $bad++; Write-Host "   message differs [$i]: $x"
    }
  }
  if ($bad -gt 0 -or $ma.Count -ne $mb.Count) { Write-Host "FAIL $name : error messages differ from rusqlite ($bad of $($ma.Count))"; $script:fail++ } else { Write-Host "ok   $name : $($ma.Count) error messages identical to rusqlite" }
}
function Lines($f) { [IO.File]::ReadAllLines($f) }
function Strip-Msg($lines) { $lines | Where-Object { $_ -notmatch '^MSG ' } }
# modernc.org/sqlite runs the first step inside Query, so an error in it comes before the column names:
# COLS and END lines are left out when a stream is compared with modernc
function Strip-Cols($lines) { $lines | Where-Object { $_ -notmatch '^(MSG|COLS|END) ' } }
$fail = 0
function Compare-Streams($name, $a, $b, $labelA, $labelB, $loose = $false) {
  if (-not $a -or -not $b) { Write-Host "FAIL $name : an output stream is empty ($labelA / $labelB)"; $script:fail++; return }
  if ($loose) { $sa = Strip-Cols $a; $sb = Strip-Cols $b } else { $sa = Strip-Msg $a; $sb = Strip-Msg $b }
  $d = Compare-Object $sa $sb -SyncWindow 0
  if ($d) {
    Write-Host "FAIL $name : $labelA vs $labelB differ ($(@($d).Count) lines)"
    $d | Select-Object -First 10 | ForEach-Object { Write-Host "   $($_.SideIndicator) $($_.InputObject)" }
    $script:fail++
  } else { Write-Host "ok   $name : $labelA == $labelB ($(@(Strip-Msg $a).Count) lines, messages excluded)" }
}

$goExe = Join-Path $work 'diff-modernc.exe'
$rustExe = Join-Path $here 'rust\target\release\diff-rusqlite.exe'
$tigrExe = Join-Path $work 'runner.exe'
New-Item -ItemType Directory -Force $work | Out-Null
if ($Regen) {
  if ($nativeLinux) { throw 'Reference regeneration uses the documented Windows Rust/Go setup; ordinary native tests use committed goldens.' }
  $env:RUSTUP_HOME = 'e:\github\Tigr\work\rust\rustup'; $env:CARGO_HOME = 'e:\github\Tigr\work\rust\cargo'
  $env:PATH = "e:\github\Tigr\work\rust\cargo\bin;E:\github\stream_version_2_AI\.toolchain\mingw\bin;$env:PATH"
  Push-Location (Join-Path $here 'rust'); try { cargo build --release 2>$null | Out-Null } finally { Pop-Location }
  Push-Location (Join-Path $here 'go'); try { go build -o $goExe . } finally { Pop-Location }
  foreach ($s in $Scenarios) {
    $scn = Join-Path $here "$s.txt"
    Run-In (New-WorkDir "rust-$s") $rustExe @($scn) (Join-Path $expected "$s.rusqlite.out")
    Run-In (New-WorkDir "go-$s") $goExe @($scn) (Join-Path $expected "$s.modernc.out")
  }
}

if (-not $nativeLinux) {
  & $Daomai build (Join-Path $here 'runner.tg') -o $tigrExe --path $root | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'build of runner.tg failed' }
}
if ($Linux -or $nativeLinux) {
  $stage = Join-Path $work 'linux-stage'
  New-Item -ItemType Directory $stage | Out-Null
  Copy-Item (Join-Path $here 'runner.tg') $stage
  Copy-Item (Join-Path $root 'tests/linux/sqlite_sys.tg') $stage
  & $Daomai build (Join-Path $stage 'runner.tg') -o (Join-Path $stage 'runner') --path $root --target linux-x64 | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'linux build of runner.tg failed' }
}

foreach ($s in $Scenarios) {
  $scn = Join-Path $here "$s.txt"
  Write-Host "== scenario $s"
  $rust = Lines (Join-Path $expected "$s.rusqlite.out")
  $go = Lines (Join-Path $expected "$s.modernc.out")
  if (-not $nativeLinux) {
    Run-In (New-WorkDir "tigr-win-$s") $tigrExe @($scn) (Join-Path $work "$s.tigr-windows.out")
    $tigrWin = Lines (Join-Path $work "$s.tigr-windows.out")
    Compare-Streams "$s/windows" $rust $tigrWin 'rusqlite' 'tigr(windows)'
    Compare-Streams "$s/windows" $go $tigrWin 'modernc' 'tigr(windows)' $true
    Compare-Messages "$s/windows" $rust $tigrWin
  }
  Compare-Streams "$s/reference" $rust $go 'rusqlite' 'modernc' $true
  if ($Linux -or $nativeLinux) {
    $w = New-WorkDir "tigr-linux-$s"
    if ($nativeLinux) {
      Run-In $w (Join-Path $stage 'runner') @($scn) (Join-Path $work "$s.tigr-linux.out")
      $tigrLin = Lines (Join-Path $work "$s.tigr-linux.out")
      Compare-Streams "$s/linux" $rust $tigrLin 'rusqlite' 'tigr(linux)'
      Compare-Streams "$s/linux" $go $tigrLin 'modernc' 'tigr(linux)' $true
      Compare-Messages "$s/linux" $rust $tigrLin
      continue
    }
    $wslStage = To-Wsl $stage; $wslWork = To-Wsl $w; $wslScn = To-Wsl $scn
    # run from a Linux-native temp dir (a real ext4 file system, not drvfs); the script is a file so
    # that wsl.exe does not expand its variables
    $sh = "set -e`nd=`$(mktemp -d)`ncp '$wslStage/runner' `$d/runner`nchmod +x `$d/runner`ncp '$wslWork/notadb.bin' `$d/`ncd `$d`n./runner '$wslScn' > '$wslWork/out.txt'`n"
    [IO.File]::WriteAllText((Join-Path $w 'run.sh'), $sh)
    wsl -d Debian -- sh "$wslWork/run.sh"
    if ($LASTEXITCODE -ne 0) { throw "WSL runner failed; see $w/run.sh" }
    Copy-Item (Join-Path $w 'out.txt') (Join-Path $work "$s.tigr-linux.out") -Force
    $tigrLin = Lines (Join-Path $work "$s.tigr-linux.out")
    Compare-Streams "$s/linux" $rust $tigrLin 'rusqlite' 'tigr(linux)'
    Compare-Streams "$s/linux" $go $tigrLin 'modernc' 'tigr(linux)' $true
    Compare-Messages "$s/linux" $rust $tigrLin
  }
}
if ($fail -gt 0) { Write-Host "$fail comparison(s) failed"; exit 1 }
Write-Host 'all comparisons passed'
Write-Host "artifacts=$work"
