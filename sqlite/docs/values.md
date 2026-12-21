# Values and types

A `Value` has `kind`, `i`, `text`, `blob` and `is_null()`.

| Build with | Kind | Read from |
|---|---|---|
| `null()` | `SQLITE_NULL` | `is_null()` |
| `integer(v)`, `boolean(v)` (1 or 0) | `SQLITE_INTEGER` | `i` |
| `real_bits(bits)`, `real(f)` | `SQLITE_FLOAT` | `i` (the bits), `value_float(v)` |
| `text(s)` | `SQLITE_TEXT` | `text` |
| `blob(data)` (`list[u8]`), `blob_of(items)` (`list[int]`) | `SQLITE_BLOB` | `blob` |

`value_kind_name(kind)` gives `"INTEGER"`, `"REAL"`, `"TEXT"`, `"BLOB"` or `"NULL"`.

## INTEGER

The full signed 64-bit range of `int`, with no conversion.

## TEXT and BLOB

TEXT is UTF-8. A NUL inside a text is kept in both directions, although SQL's `length()` counts only up to it. Bytes that are not valid UTF-8 come back from `get_text` as U+FFFD; use `get_blob` when the exact bytes matter. `text_of_bytes(b)` turns UTF-8 bytes into a `str`.

## REAL

A REAL is held as the bit pattern of its IEEE-754 double in an `int`, because the module was written for a compiler that could not pass a `double` to C.

- `real_bits(bits)` and `get_real_bits(i)` work on every tested target. `get_real_bits` also converts an INTEGER column.
- `real(f)`, `value_float(v)` and `get_real(i)` use `float` and are meant for Windows programs.
- A NaN bound as REAL becomes NULL.
- `real_selftest()` checks that the loaded library stores values the way this mechanism expects. `open` runs it once; if it fails, binding or reading a REAL raises `SqliteError` (`SQLITE_MISUSE`).

Native Windows x64 and Linux x64 threads may bind REAL values concurrently when
each thread owns its connection and statements. Initialization validates an
immutable template once under a dynamic SQLite mutex and publishes readiness
atomically. Each bind duplicates the template, modifies only that private copy,
and frees it after SQLite copies the bound value, including when binding fails.
The template and initialization mutex live until process exit. This does not
make managed Tigr connections, statements or values a cross-thread API.

If allocating the initialization mutex or validating the layout fails, REAL
operations are refused; INTEGER and TEXT remain available. Failure to allocate
a per-bind duplicate reports `SQLITE_NOMEM`.

```tigr
import sqlite

def main() -> None:
    db: sqlite.Connection = sqlite.open_memory()
    db.execute_batch("CREATE TABLE v (x)")
    b: list[u8] = [0, 255]
    for value in [sqlite.integer(42), sqlite.text("héllo"), sqlite.blob(b), sqlite.null(), sqlite.real_bits(4611686018427387904)]:
        db.execute("INSERT INTO v VALUES (?)", [value])

    empty: list[sqlite.Value] = []
    for row in db.query_all("SELECT x FROM v ORDER BY rowid", empty):
        print(sqlite.value_kind_name(row[0].kind), row[0].i, row[0].text, len(row[0].blob))
    db.close()

main()
```

The last row holds 2.0, whose bit pattern is `4611686018427387904`.
