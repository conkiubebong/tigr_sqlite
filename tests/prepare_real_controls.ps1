param([Parameter(Mandatory=$true)][string]$OutputDirectory)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$encoding=[Text.UTF8Encoding]::new($false)
foreach($platform in @('linux','windows')) {
    $system=if($platform -eq 'linux'){'_sys_linux.tg'}else{'_sys_win.tg'}
    $original=[IO.File]::ReadAllText((Join-Path $root "sqlite/$system")).Replace("`r`n","`n")
    foreach($kind in @('mutex','dup','layout','prepare','publish')) {
        $stage=Join-Path $OutputDirectory "$platform-$kind"
        New-Item -ItemType Directory -Force $stage | Out-Null
        $code=$original
        if($kind -eq 'mutex') {
            $code=$code.Replace('return _x_mutex_alloc(kind)','return 0')
        } elseif($kind -eq 'dup') {
            $code=$code.Replace('    return _x_value_dup(v)',"    _PROBE_COUNT[0] += 1`n    if _PROBE_COUNT[0] > 2:`n        return 0`n    return _x_value_dup(v)")
            $code+="`n_PROBE_COUNT: list[int] = [0]`n"
        } elseif($kind -eq 'layout') {
            $code=$code.Replace('return _x_bind_value(st, i, v)','return _x_bind_int64(st, i, 99)')
        } elseif($kind -eq 'prepare') {
            $code=$code.Replace('    return _x_prepare_v2(db, sql, nbyte, out, tail)',"    _PROBE_COUNT[0] += 1`n    if _PROBE_COUNT[0] == 2:`n        mem.write_i64(out, 0)`n        return i32(7)`n    return _x_prepare_v2(db, sql, nbyte, out, tail)")
            $code+="`n_PROBE_COUNT: list[int] = [0]`n"
        } else {
            $code=$code.Replace('    return _x_mutex_alloc(kind)',"    candidate: int = _x_mutex_alloc(kind)`n    if candidate != 0:`n        pointer: int = mem.address_of(_PROBE_MUTEX)`n        mem.atomic_add(pointer, 1)`n        while mem.atomic_load(pointer) < mem.atomic_load(pointer + 16):`n            pass`n    return candidate")
            $code=$code.Replace('    _x_mutex_free(mutex)',"    _x_mutex_free(mutex)`n    mem.atomic_add(mem.address_of(_PROBE_MUTEX) + 8, 1)")
            $code+="`n_PROBE_MUTEX: list[int] = [0, 0, 0]`n`ndef probe_set_threads(count: int) -> None:`n    mem.atomic_store(mem.address_of(_PROBE_MUTEX) + 16, count)`n`ndef probe_mutex_count(index: int) -> int:`n    return mem.atomic_load(mem.address_of(_PROBE_MUTEX) + index * 8)`n"
        }
        [IO.File]::WriteAllText((Join-Path $stage 'sqlite_sys.tg'),$code,$encoding)
        $fixture=if($kind -eq 'publish'){'real_mutex_publish.tg'}else{'real_error_control.tg'}
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot $fixture) -Destination (Join-Path $stage 'main.tg')
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot "real_platform/$platform/real_thread_platform.tg") -Destination $stage
    }
}
Write-Host "Prepared isolated REAL controls under $OutputDirectory"
