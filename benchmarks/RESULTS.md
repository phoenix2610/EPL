# EPL engine — v1.12 update

Measured on the same machine with `--no-cache` (so the parse is real, not a
cache load). Medians of 15 runs, full process spawn.

| workload | v1.11 | v1.12 | |
|---|---|---|---|
| lex + parse 2,000 lines | 20.7 ms | 2.7 ms | 7.7× |
| lex + parse 20,000 lines | 291 ms | 51 ms | 5.7× |
| arithmetic loop, 400k | 43.3 ms | 24.8 ms | 1.7× |
| arithmetic loop, 3M | 400 ms | 234 ms | 1.7× (CPython: 252 ms) |
| 200 variables in scope | 8.1 ms | 4.6 ms | 1.8× |
| function calls, 50k | 15.5 ms | 13.2 ms | 1.2× |
| **peak RAM, 20,000-line program** | **583 MB** | **47 MB** | **12×** |

What changed:

1. **Tokens hold a pointer, not a 1 KB buffer.** Token text is interned:
   each distinct word is stored once for the whole process. `sizeof(Token)`
   went from 1,036 B to 24 B.
2. **AST nodes are allocated at their real size.** A node used to be as big
   as the largest node type (an HTML element, 2.6 KB). `tools/gen_ast_serial.py`
   now also emits `ast_sizes.inc`, the header plus the one union member each
   type uses. Fixes 1 and 2 removed ~240 ms of kernel time spent handing out
   pages, and are the 12× RAM drop.
3. **The lexer uses hash lookups.** It used to scan the keyword and phrase
   tables linearly for every word, ~400 `strcmp` calls per word. Phrase
   extension now stops as soon as no phrase can match. Token streams are
   byte-identical to before across all 63 EPL files in the repo.
4. **Loops reuse their scope.** Each pass used to allocate and free a scope.
   It's now kept between passes and rebuilt only if the body created a name,
   so every pass still starts clean.
5. **Values are recycled** through a free list, and call arguments are moved,
   not copied, into the callee's scope.

Still slow: function calls (~260 ns each). Every variable read copies its
value, so the next step is reference counting or a bytecode VM.

All changes were checked under AddressSanitizer and UBSan: the full test
suite, all 42 eval reference programs, every program in the repo, and 6,000
fuzzed inputs, with no reports.

### About "0 bytes" in btop

A typical EPL program finishes in 1–40 ms with 2–3 MB resident, so it has
exited before btop's next sample (every 1–2 s). A long-running program (a
`serve on socket` daemon, a 3-million-iteration loop) shows up at about
2.6 MB.

---

# EPL v1.9 vs CPython 3.14 — Measured Comparison

Reproduce: `cd benchmarks && ./run.sh`

| | |
|---|---|
| **CPU** | AMD Ryzen 5 7235HS (8 threads) |
| **EPL** | v1.9, gcc 16.1.1, `-Wall -std=c11 -O2 -g` (post AST/token resize) |
| **Python** | CPython 3.14.5 |
| **Method** | 60 timed runs after 8 warmup runs, full process spawn, stdout+stderr to `/dev/null`. Medians reported. |

Both programs produce **byte-identical output** (`diff` verified).

---

## 1. Headline: EPL wins the stated benchmark

```
test.EP    1.15 ms      ← EPL 11.9x faster
test.py   13.77 ms
```

But that number is almost entirely **process startup**, not language speed:

```
empty file:   EPL 0.64 ms   |   Python 13.64 ms      ← EPL 21x faster
```

Python pays ~13 ms to import its runtime before executing a single byte. EPL
is a 223 KB (stripped) C binary with no import machinery. Subtract startup and the
picture inverts:

| | EPL | Python |
|---|---|---|
| total | 3.65 ms | 13.77 ms |
| − startup | 0.64 ms | 13.64 ms |
| **= actual work** | **3.01 ms** | **0.13 ms** |

**On the work itself, Python is ~23x faster here.** EPL wins the wall clock
only because it starts 13 ms sooner.

---

## 2. Where the time actually goes

### 2.1 Front-end (lexing + parsing) — EPL's real bottleneck

2000 trivial statements (`set vN as N`):

| | per line |
|---|---|
| EPL | **11.1 µs** |
| Python | **3.5 µs** |
| | Python **3.2x faster** |

> Was 42.7 µs/line before the AST/token resize (§2.4) — a 3.8x front-end
> improvement from shrinking `sizeof(ASTNode)` 32 KB → 2.5 KB and
> `sizeof(Token)` 4108 B → 1036 B.

Isolating the cause — 2000 comment lines (lexer reads them, no keyword lookup)
vs 2000 real statements:

| line type | per line |
|---|---|
| comments (no table lookup) | 5.3 µs |
| real tokens (4 words) | 39.7 µs |

**~87% of front-end time is keyword/phrase table scanning.** Per identifier the
lexer does a linear `strcmp` walk of 164 keyword entries, plus up to 4
phrase-extension attempts against 64 phrase entries — roughly **420 `strcmp`
calls per word**.

This is the single highest-leverage optimisation available: a hash table or
perfect hash would cut front-end time by close to an order of magnitude.

### 2.2 Break-even

EPL's 13 ms startup advantage is consumed by front-end cost at:

```
13.0 ms / (11.1 − 3.5) µs per line  ≈  1,700 lines of source
```

> **EPL is faster than Python for scripts under roughly 1,700 lines**
> (was ~330 before the AST/token resize).
> Above that, Python's faster front-end wins — because EPL re-lexes and
> re-parses from source on every run, with no bytecode cache.**

Python writes `.pyc` files; EPL has no equivalent.

### 2.3 Execution throughput

Steady-state cost per operation, startup subtracted:

| workload | EPL | Python | winner |
|---|---|---|---|
| arithmetic loop (400k) | 89 ns/iter | 78 ns/iter | Python 1.13x |
| arithmetic loop (2M) | 86 ns/iter | 77 ns/iter | Python 1.11x |
| string concat + int→str (20k) | 218 ns/op | 159 ns/op | Python 1.37x |
| activity/function call (50k) | 281 ns/call | 124 ns/call | Python 2.27x |

EPL's tree-walking interpreter is within ~15% of CPython's bytecode VM on
arithmetic — genuinely respectable. Function calls are its weakest area,
because every call allocates a fresh `Env` and `strdup`s each parameter name.

---

### 2.4 Memory: AST and token sizing (fixed in v1.9)

`ASTNode` is a union, so its size is set by its largest member. `html_element`
holds 8 string fields; when `MAX_TOKEN_LEN` was raised 256 → 4096 (commit
`cd11b61`, to fix long EPF literals), `sizeof(ASTNode)` became **32 KB** — so a
`set x as 5` node in a logic file cost 32 KB. `sizeof(Token)` was 4108 B, making
the token array alone ~314 MB for 20 kLOC.

Fixed by splitting the bounds by purpose — `MAX_TEXT_LEN` 512 for user-visible
text, `MAX_IDENT_LEN` 128 for identifiers, `MAX_TOKEN_LEN` 1024 for the lexer —
and routing every AST write through `AST_SET_STR`, which bounds by
`sizeof(dst)` and **reports truncation instead of applying it silently**. The
longest literal in this repo is 244 chars, so the bounds carry ~2x headroom.

| | before | after | |
|---|---|---|---|
| `sizeof(ASTNode)` | 32,816 B | 2,608 B | **12.6x** |
| `sizeof(Token)` | 4,108 B | 1,036 B | **4.0x** |

Measured effect:

| workload | RSS before | RSS after | parse before | parse after |
|---|---|---|---|---|
| `library.ep` (455 lines) | 39.9 MB | 7.6 MB | — | — |
| 1 kLOC | 86.0 MB | 13.3 MB | 51.1 ms | **10.0 ms** |
| 5 kLOC | 420.5 MB | 56.5 MB | 233.2 ms | **48.2 ms** |
| 20 kLOC | **1,674 MB** | **218 MB** | 940.3 ms | **218.9 ms** |

**7.7x less memory and 4.3x faster parsing**, with all 19 golden outputs
(generated HTML/JS/CSS and `.EP` stdout) byte-identical and 22/22 tests green.

---

## 3. Complexity analysis

This is where the two diverge structurally, not just by constant factors.

### 3.1 Variable lookup — O(n) → O(1) (fixed in v1.10)

`env_get` was a linear `strcmp` scan of each scope, walking the parent chain —
O(v) in the number of names in scope. Registering thousands of activities
(exactly what a large codebase, or the workspace indexer, does) was therefore
O(v²). It was the top bottleneck after the `.EPC` cache removed parse cost.

**Fixed:** each `Env` is now an open-addressing hash table (FNV-1a + linear
probing, load factor < 3/4). The scope chain and every `env_*` signature are
unchanged; only the storage changed.

Measured — 50,000 reads of the last-declared variable, end-to-end:

| variables in scope | before (linear) | after (hash) |
|---|---|---|
| 5 | 8.5 ms | 10.1 ms |
| 50 | 32.2 ms | 9.9 ms |
| 200 | **98.1 ms** | **8.4 ms** |
| 1,000 | (not measured) | 15.1 ms* |

Lookup is now **flat** in scope size, as Python's is. At 200 names in scope
that is **11.7x faster**, and against CPython the same workload went from
**5.28x slower to 2.28x faster**. (*The 1,000-name figure is dominated by the
1,000 initial assignments, not the lookups.)

| | EPL (v1.10) | CPython |
|---|---|---|
| local lookup | O(1) hash | O(1) array slot (`LOAD_FAST`) |
| global lookup | O(1) hash × depth | O(1) hash |
| assignment | O(1) amortised | O(1) |

**This was the most important fix for the ecosystem goal.** A library that
brings many names into scope no longer makes every lookup in that scope slower
for its callers — the cost that would have been paid by everyone, invisibly, is
gone. Doing this before `import` shipped means the module system is built on an
O(1) symbol table, not retrofitted onto an O(n) one.

### 3.2 Per-iteration allocation

Every loop iteration in EPL does:

```c
Env *loop_env = env_new(env);                 // malloc
env_set(loop_env, var, val_number(i));        // malloc + strdup(var)
exec_block(...);
env_free(loop_env);                           // free
```

That is ≥3 heap operations plus a `strdup` of the loop variable's **name**, on
every single iteration. CPython reuses a frame and stores locals in a
preallocated array. This is the bulk of the 86 ns/iter arithmetic cost.

### 3.3 Keyword lookup

| | EPL | CPython |
|---|---|---|
| identifier → token | O(164) `strcmp` | O(1) hash |
| phrase matching | O(4 × 64) `strcmp` | n/a |

### 3.4 Where EPL is structurally equal or better

| | |
|---|---|
| **Startup** | O(1) — no runtime import graph. 21x faster, and this is architectural, not incidental. |
| **JSON** | Both O(n) single-pass recursive descent (v1.9 `json.c`). |
| **Memory** | 6.1 MB peak RSS vs Python's 11.0 MB; 223 KB stripped binary. |
| **Collections** | `total of`, `average of`, `where` filters are O(n) — same as Python's builtins. |
| **Graph BFS** | O(V+E), textbook. |

---

## 4. Verdict

**EPL is faster where it was designed to be, and the win is real:**

- Short scripts, CLI tools, hooks, systemd units, IPC daemons that start and
  exit constantly. A 3 ms cold start against Python's 13 ms is a genuine
  architectural advantage no amount of Python optimisation removes.
- This is precisely the NOVA daemon use case, and it validates that thesis.

**Python is faster everywhere else**, and the gap widens with program size:

- 12x faster front-end, so EPL loses on any script over ~330 lines.
- O(1) vs O(n) variable access, so EPL degrades as programs grow.
- 2.3x faster function calls, which is the operation libraries do most.

**The honest framing for launch:** EPL is not "faster than Python." It is
*faster to start* than Python, competitive on arithmetic, and slower on
everything that scales. For its stated niche — LLM-generated glue code, short
automation scripts, always-restarting daemons — that trade is correct.
Claiming general speed superiority would be disproven by anyone who benchmarks
a 500-line program.

---

## 5. Scaling to 100,000 lines

### 5.1 First — what 100 kLOC actually looks like

Real codebases do not put 100 kLOC in one file. Files stay small for cohesion.
For reference, this repo:

| file | lines |
|---|---|
| `grades.EP` | 28 |
| `calculator.EP` | 84 |
| `orbital.EPF` | 142 |
| `factory.EPF` | 270 |
| `library.ep` | 455 |
| `parser.c` (the interpreter itself) | 2,913 |

So **100 kLOC means ~100 files of ~1,000 lines**, not one enormous file. The
single-file numbers in §5.4 are a bounding exercise, not the real case.

### 5.2 The realistic shape: 100 files × 1,000 lines

Measured on a generated 100 kLOC codebase (100 modules of 1,000 lines each):

| | time |
|---|---|
| **EPL** — runs **one** 1 kLOC file | **9.5 ms** |
| Python — loads 1 of 100 modules | 14.0 ms |
| Python — loads 10 of 100 | 17.7 ms |
| Python — loads **all 100** (the whole 100 kLOC) | **55.3 ms** |

> After the v1.9 AST/token resize, EPL parses a 1 kLOC file in 9.5 ms and now
> **beats** CPython's 13.4 ms module load. CPython still loads the entire
> 100 kLOC codebase in 55 ms — but the per-file gap is closed.

Two reasons: cached bytecode (`.pyc`), and lazy loading — Python only pays for
modules actually imported, so a large codebase costs nothing until used.

### 5.3 Real EPL files today

At the sizes EPL files actually are, it holds up well:

| file | lines | EPL |
|---|---|---|
| `grades.EP` | 28 | 1.0 ms |
| `orbital.EPF` | 142 | 2.6 ms |
| `library.ep` | 455 | 5.4 ms |
| `factory.EPF` | 270 | 79.0 ms *(multipage — writes 5 HTML files)* |

Against Python's ~13 ms floor, EPL now wins comfortably up to ~1,700 lines.
**Per file, EPL is comfortably ahead.** A 100 kLOC EPL "codebase" today is really
100 independent scripts, each of which runs in 3–50 ms. That is a perfectly
coherent deployment model — it is how shell scripts and systemd units work,
and it is exactly NOVA's daemon-per-file design.

### 5.4 The v1.10 warning: imports without a cache

EPL cannot span files today (no import system), so the question becomes: what
happens when v1.10 adds one?

Modelled by parsing N concatenated 1 kLOC modules — what a naive import that
re-parses each dependency would cost:

| modules | kLOC | EPL | Python (`.pyc`) |
|---|---|---|---|
| 1 | 1 | 10.0 ms | 13.0 ms |
| 5 | 5 | 48.2 ms | 15.5 ms |
| 10 | 10 | 98.4 ms | 18.5 ms |
| 20 | 20 | **218.9 ms** | **20.6 ms** |

EPL grows at ~11 ms **per imported module, on every single run** (down from
~47 ms before the resize). Python grows at ~0.4 ms per cached module. At 20
modules that is still a **10x gap**, and it widens linearly.

> **This is the most important design decision in v1.10.** An import system
> that re-parses its dependencies turns a 20-module program into a ~1 second
> startup — destroying the startup advantage that is EPL's entire performance
> thesis. A parsed-AST cache (`.EPC`, invalidated by mtime, exactly as CPython
> does with `.pyc`) has to ship *with* imports, not after them.

### 5.5 Single-file ceiling (bounding case)

For completeness — if someone did try one huge file:

- **1 MB source cap**, `MAX_SOURCE_SIZE` in [main.c:22](../build/main.c#L22).
  At `library.ep` density (36.7 bytes/line) that is a hard ceiling of
  **~28,600 lines**; a 100 k-line file is rejected outright.
- Scaling is **O(n²)** when every line declares a new global, because
  `env_set` scans the scope before appending. Measured exponent climbs
  `O(n^1.02)` → `O(n^1.17)` → `O(n^1.33)` → `O(n^1.55)` across 1 k→50 k lines;
  fit `t(n) = 1.44e-06·n² + 3.81e-02·n` predicts 5,511 ms at 50 k against
  5,512 ms measured. Extrapolated to 100 k: **~18 s**.
- Structured into activities instead, scaling is linear (`O(n^0.97)`) at
  ~45 µs/line → **~4.5 s** at 100 k.

Since real files are ~1 kLOC, the 1 MB cap is not the practical problem. The
per-run parse cost is.

---

## 6. Prioritised optimisations

| # | Fix | Est. gain | Effort |
|---|---|---|---|
| 1 | Hash table for `keyword_table` / `phrase_table` | ~10x front-end; moves break-even from ~330 to ~3000 lines | Low |
| ~~2~~ | ~~Hash map `Env`~~ — **shipped in v1.10** (§3.1) | O(n)→O(1) lookup; 11.7x at 200 names, flat thereafter | done |
| 3 | Reuse loop `Env` instead of new/free per iteration | ~20–30% on loops | Low |
| 4 | Intern identifier names (pointer compare, no `strdup` per bind) | Compounds with 2 and 3 | Medium |
| ~~5~~ | ~~Parsed-AST cache (`.EPC`)~~ — **shipped in v1.10** | 2.9x on the front end; 1.9–2.2x end-to-end. See `documentation/EPL_v1.10_EPC_Cache.md` | done |
| 6 | Raise/remove the 1 MB `MAX_SOURCE_SIZE` cap | Unblocks files >28 k lines — low priority, real files are ~1 kLOC | Trivial |

Items 1 and 3 are low effort and would together roughly double EPL's
advantage window. Item 2 matters most for the v1.10 library ecosystem.

> `-O2` was itself worth **1.55x** and was not enabled before v1.9 — the
> Makefile shipped `-g` with no optimisation flag.
