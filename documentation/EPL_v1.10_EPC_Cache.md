# EPL v1.10 — `.EPC` Parsed-AST Cache

> EPL's defining performance property is that it starts ~20x faster than
> Python. That property is paid for out of a fixed budget: every run re-lexes
> and re-parses the whole source. `.EPC` stops paying it twice.

**New files:** `epc.c`, `epc.h`, `tools/gen_ast_serial.py`, `ast_serial.inc` (generated), `tests/epc_test.sh`
**Changed:** `main.c`, `Makefile`, `.gitignore`

---

## 1. Why

EPL parses from source on every invocation, at ~11 µs/line. A program spanning
20 modules of 1,000 lines pays ~210 ms of pure re-parsing before executing
anything. CPython pays that cost once and caches bytecode in `__pycache__`;
subsequent loads cost ~0.4 ms per module.

Without a cache, adding an import system would have made this worse in exactly
the situation EPL is supposed to win — programs that start, do a little work,
and exit. `.EPC` is therefore a prerequisite for `import`, not a follow-up.

## 2. What it does

Running `program.EP` writes `program.EPC` beside it. Later runs load the parsed
AST directly and skip the lexer and parser entirely.

```bash
./epl program.EP                  # parses, writes program.EPC
./epl program.EP                  # loads program.EPC
./epl --cache-status program.EP   # report which path was taken
./epl --no-cache program.EP       # ignore and do not write the cache
EPL_NO_CACHE=1 ./epl program.EP   # same, via the environment
make clean-cache                  # delete every .EPC in the tree
```

`.EPC` files are build artifacts and are in `.gitignore`.

## 3. Correctness model

**The cache may change how fast a program starts. It may never change what the
program does.** A cache is used only when every one of these matches:

| check | catches |
|---|---|
| `"EPLC"` magic | unrelated file |
| format version | a future encoding change |
| AST layout fingerprint | any edit to `ast.h` |
| source size | edited source |
| source mtime | edited source |
| exact end-of-stream | truncated or appended file |

Any mismatch is **not an error** — it falls through to a normal parse and
rewrites the cache. A corrupt, truncated, stale, or foreign `.EPC` can only
cost time, never correctness.

Writes go to a temporary file and are `rename()`d into place, so a crash or a
concurrent reader never sees a half-written cache. A failed write (read-only
directory, full disk) is silently ignored — the program still runs.

## 4. How the serializer stays correct

The node layout is **not hand-written**. `tools/gen_ast_serial.py` reads
`ast.h`, uses the `/* NODE_X */` tag above each union member to map node types
to members, enumerates each member's fields, and emits `ast_serial.inc` — an
`offsetof`-based descriptor for all 106 node types (98 with a payload, 8
data-free leaves such as `NODE_BREAK` and `NODE_NOW`).

The Makefile regenerates it whenever `ast.h` changes, and a `_Static_assert`
fails the build if the table and the enum disagree. The generated fingerprint
(`AST_LAYOUT_HASH`) is derived from `ast.h`, so editing the AST automatically
invalidates every existing cache in the world.

This is the part that would otherwise rot: a hand-written serializer that
silently forgets a new field would produce a subtly wrong AST — the exact class
of silent failure v1.9 set out to eliminate.

### Encoding

Little-endian, pre-order, length-prefixed strings:

```
header : "EPLC" | fmt u32 | layout u32 | src_size u64 | src_mtime i64
node   : type u16 | line i32 | end_line i32 | col i32 | fields…
  F_STR  : len u32 | bytes        (NUL not stored)
  F_RAW  : fixed bytes            (ints, doubles, enums)
  F_NODE : present u8 | node
  F_LIST : count u32 | node × n
```

## 5. Measured

Front-end only, isolated (`epc_load` vs `lex + parse`):

| workload | lex+parse | `epc_load` | |
|---|---|---|---|
| 1 kLOC | 4.1 ms | 2.6 ms | **1.6x** |
| 20 kLOC (20 modules) | 137.6 ms | 47.8 ms | **2.9x** |

End-to-end, including execution:

| workload | cold | hot | | cache size |
|---|---|---|---|---|
| `library.ep` (455 lines) | 5.1 ms | 2.6 ms | 1.95x | 27 KB (1.7x src) |
| 1 kLOC | 9.9 ms | 4.5 ms | 2.21x | 50 KB (2.8x src) |
| 5 modules | 48.0 ms | 22.1 ms | 2.17x | 252 KB |
| 10 modules | 95.2 ms | 46.2 ms | 2.06x | 503 KB |
| 20 modules | 208.1 ms | 111.9 ms | 1.86x | 1,008 KB |

End-to-end gain is smaller than the front-end gain because execution now
dominates: 20 modules define 4,000 activities, and `env_set` is an O(n) scan,
so registering them is O(n²). **That is now the top bottleneck** — see
`benchmarks/RESULTS.md` §3.1. Fixing it is the next optimisation, and it also
matters far more once libraries exist.

## 6. Tests

`tests/epc_test.sh` (run by `make test`) covers the ways a cache can go wrong:

1. cache created on first run
2. cold output correct
3. hot output identical to cold
4. second run genuinely reports a hit
5. edited source is re-parsed, never served stale
6. corrupt cache falls back to source
7. truncated cache falls back to source
8. wrong format/layout stamp falls back
9. `--no-cache` neither reads nor writes
10. `EPL_NO_CACHE=1` likewise
11. unwritable directory still runs
12. a program exercising collections, filters, conditionals, loops, activities,
    JSON and error handling round-trips byte-identically

Plus the existing 22-case suite run both cold and cache-hot, and all 19 golden
outputs (generated HTML/JS/CSS from every `.EPF`, and `.EP` stdout) verified
byte-identical in both states.

## 7. Known limits

- **No cross-file dependency tracking.** Each `.EPC` is validated against its
  own source only. When `import` lands, a module's cache must also record its
  dependencies' identities, or editing a dependency will leave a stale parent
  cached. This is the one piece that must be designed alongside imports.
- **Cache files are ~2.8x source size**, against CPython's ~1.6x. Most of the
  excess is fixed-width `F_RAW` fields; variable-width integer encoding would
  close much of the gap.
- **Loading allocates each node separately.** `sizeof(ASTNode)` is 2,608 bytes,
  so a bulk arena allocation would cut `epc_load` further.
