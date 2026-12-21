# REAL isolation regression

`real_thread_isolation.tg` gives every native worker its own SQLite connection,
statement and values. Only fixed raw records and atomics cross thread boundaries.
The module's four-integer initialization buffer never moves or changes size.
Readiness is published after the immutable template and validated flag offset
are complete. Each bind owns and frees its own protected duplicate.

The test requires `tigr_thread`. Stage the fixture with the matching files from
`real_platform/windows` or `real_platform/linux` beside it, then build with this
module checkout and the thread module as explicit search paths. The Linux
selector must be beside the staged entry file; do not replace the checkout's
default Windows selector.

```powershell
$stage = Join-Path $env:TEMP ('sqlite-real-' + [guid]::NewGuid())
New-Item -ItemType Directory $stage | Out-Null
Copy-Item tests/real_thread_isolation.tg "$stage/main.tg"
Copy-Item tests/real_platform/windows/*.tg $stage
& $compiler build "$stage/main.tg" --path $moduleRoot --path $threadRoot --no-cache -o "$stage/real.exe"
foreach ($state in @('cold', 'warm')) {
    foreach ($threads in @(1, 4, 8, 72)) {
        & "$stage/real.exe" $threads 2000 $state
    }
}
& "$stage/real.exe" lifetime
```

For Linux, use the Linux platform files and `--target linux-x64`, then execute
the resulting ELF in a fresh WSL ext4 directory. Keep each run's stdout, stderr,
exit status, timeout, executable hash and compiler/RT identities. Use a new
working directory for the ordinary API and differential suites too; their
database names are fixed. Do not run them from the module checkout.

`prepare_real_controls.ps1 -OutputDirectory <fresh-directory>` generates
separate Windows and Linux system-layer overrides for these controls:

- `mutex`: initialization mutex allocation fails; REAL is refused, INTEGER/TEXT work.
- `dup`: a per-bind duplicate allocation fails with `SQLITE_NOMEM`.
- `layout`: the existing layout validation rejects an incompatible representation.
- `prepare`: initialization statement preparation fails and REAL stays refused.
- `publish`: hold all mutex candidates until every worker has allocated one;
  72 workers must retain one published mutex and free the other 71.

Build each generated `main.tg` with the same module and thread paths. Pass its
control name to the first four programs and `72` to the publication control.
Use one fresh process per control.

The REAL matrix includes positive/negative zero, finite bit patterns, NaN-to-NULL
and INTEGER-to-REAL conversion. The lifetime mode repeatedly exercises successful
and out-of-range binds at 100, 1,000 and 10,000 rounds. SQLite's reported allocation
must remain within 4 KiB of the first checkpoint; this measures the new native
duplicate lifetime, not all Tigr process memory.

## Qualification

The final source was verified with clean DaoMai 0.2.37 source
`32072630dc59a90b5843ca20499d890c58739875`, using its exact packaged compiler and
sibling runtime without a package `--path` fallback:

- Compiler SHA-256: `6affc875aa3f7207d7aafa35309d65d23948e24fb53d953b9a03fa62855e23e3`.
- `rt/utf.tg` SHA-256: `7e5d3f8df9f2e250416a1dd4c3129a54972bc7f20c01da8458b27cfe2ab25a31`.
- Windows `winsqlite3.dll` 3.43.2 and Linux `libsqlite3.so.0` 3.46.1 each pass
  all 114 existing API checks, the two committed differential scenarios against
  rusqlite/modernc results, the full cold/warm thread matrix and every control.
- SQLite memory remains 63,456 bytes on Windows and 61,720 bytes on Linux at
  all three lifetime checkpoints. Publication reports 72 allocations/71 frees
  on each platform. All 52 captured invocations and 14 comparisons pass.

This is library numeric correctness evidence. It makes no Router performance,
causal attribution, arbitrary third-party DLL or release-promotion claim.
