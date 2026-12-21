# Architecture and tests

## Layout

A platform-independent core (`sqlite/_core.tg`) sits over a system layer chosen by `sqlite_sys.tg`. The three layers `_sys_win.tg`, `_sys_windll.tg` and `_sys_linux.tg` are generated from one function table:

```
powershell -NoProfile -ExecutionPolicy Bypass -File tools/gen_sys.ps1
```

Edit `tools/gen_sys.ps1` or `tools/parts/`, not the generated files. `sqlite_sys.tg` must stay at the repository root: a copy inside `sqlite/` is found first and hides the program's own file.

The core uses only integers and `mem`, so that it compiles for Linux. REAL values are moved through `sqlite3_value` (see [values](values.md)).

## Tests

```
powershell -NoProfile -ExecutionPolicy Bypass -File tests/run_tests.ps1           # Windows
powershell -NoProfile -ExecutionPolicy Bypass -File tests/run_tests.ps1 -Linux    # also linux-x64 in WSL Debian
pwsh -NoProfile -File tests/run_tests.ps1                                      # native Linux host
```

`-Daomai <path>` selects the compiler; the default is `daomai` on `PATH`.
Each invocation owns a fresh temporary directory and reports its artifact path.
Native Linux selects the documented `sqlite_sys` layer automatically. The WSL
path checks both the native exit status and the expected output; a process
failure after printing a success line is still a failure. Existing fixture
databases in the checkout are left untouched.

- `tests/test_api.tg` checks the public API.
- `tests/diff/` replays `scenario.txt` and `router_store.txt` and compares the results with the recorded output of rusqlite and `modernc.org/sqlite` (protocol: [PROTOCOL.md](../../tests/diff/PROTOCOL.md)). Running it needs neither cargo nor go; `run_diff.ps1 -Regen` rebuilds the reference output and needs both.
- `tests/benchmarks/run_bench.ps1` compares speed with rusqlite and modernc; it needs cargo and go.
