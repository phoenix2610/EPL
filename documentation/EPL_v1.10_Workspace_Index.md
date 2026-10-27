# EPL v1.10 — Workspace Index (`PROJECT.EPD`)

> The reason an LLM can work on a 300 kLOC EPL codebase without a 300 kLOC
> context window. `.EPD` made one file navigable; the workspace index makes a
> whole project navigable, as a three-tier map.

**New:** `epl --index <dir>` (and `--describe` on a directory)
**Changed:** `main.c`, `describe.c`, `describe.h`
**Emits:** `<dir>/PROJECT.EPD`

---

## 1. The three-tier navigation model

A large codebase is navigated top-down, loading source only at the last step:

```
Tier 1  PROJECT.EPD      every module, its purpose, its activities + line ranges
          │              ← an LLM reads this to decide WHICH module to open
          ▼
Tier 2  module.EPD       one module's full semantic index (epl --describe file)
          │              ← confirms the exact activity and its contract
          ▼
Tier 3  module source    only the ~1 kLOC file actually being changed
```

The working set is one module. Everything else is a describe line. A 300 kLOC
project is edited with 5–10 kLOC of source ever in context.

## 2. Usage

```bash
epl --index ./src          # walk ./src recursively, write ./src/PROJECT.EPD
epl --describe ./src       # same (─-describe on a directory routes here)
epl --describe module.EP   # unchanged: single-file .EPD
```

The walk recurses, skips hidden entries and `node_modules`, and indexes every
`.EP`, `.EPF`, and `.EPDB` file. Modules are **sorted by path**, so the map is
byte-stable across runs and machines and diffs cleanly in version control.

Parsing goes through the **`.EPC` cache**, so re-indexing an unchanged project
is parse-free — measured 4.8x faster on a warm 100-module tree.

## 3. What the map looks like

```
EPD-WORKSPACE 1.0 — ./src
modules: 5   activities: 27   data: 6   views: 0   lines: 686
═════════════════════════════════════════════
Read this map to locate a module, then open that module's own .EPD,
then only that module's source. Line ranges below point into source.
═════════════════════════════════════════════

▸ billing/fines.EP   (455 lines)
    "A complete library management system … 15 books and 8 members"
    [data    ] borrow log             50          list  "Active borrowing records …"
    [activity] most borrowed book     119-132     "Returns the index of the most borrowed book"
    [activity] print summary report   370-431     "Prints aggregate library statistics …"
    …
```

Every activity and described value carries a **line range that points into
source**, so once the LLM has chosen a target it opens exactly the right lines.

## 4. Measured

Indexing this repo's real `.EP` files:

| | |
|---|---|
| source | 686 lines across 5 modules |
| `PROJECT.EPD` | **58 lines** |
| ratio | **11.8x fewer lines to read to know the whole project** |

The compression tracks the **describe ratio**, not raw line count: you describe
modules and meaningful activities, not every one-line helper. Densely-described
synthetic code compresses ~2x; real code with selective describes lands at
10–12x. The point is not raw shrinkage anyway — it is that the map is a
*routable* surface with line ranges, so only one module's source is ever loaded.

Indexing 100 modules (~100 kLOC): 66 ms cold, 14 ms warm (`.EPC`).

## 5. Cross-module call graph

`PROJECT.EPD` ends with a **CALL GRAPH** section — the semantic complement to
`.epbind` (which is a *build* ledger of source → generated files). Where the
map above says what each module *contains*, the call graph says who *depends on
whom*.

It is built by walking every module's AST — reusing the same generated
`ast_serial.inc` descriptors as the `.EPC` serializer, so the walk cannot drift
from the node definitions — recording every call site and every activity
definition. Callees are then resolved against the **definitions** (not the
describes), so resolution is complete even for undescribed or recursive
activities.

```
CALL GRAPH   (2 call sites · 1 imported-cross-module · 1 MISSING-IMPORT · 0 native/unresolved)

module imports (declared):
  billing/fines.EP  →  catalog/books.EP

cross-module callers (what breaks if you change an activity):
  billing/fines.EP:receivables
      ← main.EP: run_report  (line 2)   [MISSING IMPORT]

missing imports (call will fail — activity defined but its module is not imported):
  main.EP:run_report  →  receivables   (defined in billing/fines.EP; add: import "billing/fines.EP")  (line 2)

native/unresolved calls (builtin, or undefined — check for typos):
  main.EP:(top)  →  send_slack_alert  (line 4)
```

Since v1.10 the call graph is **import-aware** — each cross-module call is
validated against the `import` statements actually declared. Every call site
falls into one of four classes:

- **intra-module** — callee defined in the same file. Always fine; not listed.
- **imported-cross-module** — callee defined in another module that the caller
  imports (directly *or transitively* through the import graph). A real,
  legitimate dependency.
- **MISSING IMPORT** — callee is defined in the workspace, but in a module the
  caller never imports. **This call fails at runtime** (`unknown activity`).
  The diagnostic names the defining module and prints the exact `import` line to
  add. This is a static bug caught from the map alone, without running anything.
- **native/unresolved** — defined nowhere in the workspace: a builtin
  (`run`, `send json`) or a typo.

Views, each answering a real question:

- **module imports (declared)** — the dependency edges an LLM can trust, because
  they come from real `import` statements, not from name coincidence.
- **cross-module callers** — the reverse index. Before changing an activity, an
  LLM (or a human) reads exactly who calls it and from which line, so it knows
  what a change can break — *without loading any caller's source*. Callers whose
  import is missing are tagged inline.
- **missing imports** — the actionable list: calls that will fail, each with the
  fix.

Each caller is attributed to the **enclosing activity**, not just its file, so
the reverse view points at the exact activity to inspect. Resolution uses
activity *definitions* (from the AST), so it is complete even for undescribed or
recursive activities; reachability is a BFS over the declared import edges, so
transitive imports resolve correctly.

## 6. Design notes and honest limits

- **describe is intentional**, like a comment. An undescribed activity does not
  appear in the map — that is the author's choice about what to surface, not a
  gap. The index is only as complete as the describes, exactly as docs are only
  as complete as the docstrings.
- **The map itself grows with the project.** For thousands of modules, tier 1
  should split further — a top routing map of *module purposes only* (no
  per-activity lines), with the current per-activity detail demoted to tier 1.5.
  The format is designed to allow that split without changing tiers 2–3.
- **Call resolution is import-aware (v1.10).** A cross-module call is validated
  against declared imports, so a legitimate dependency and a missing-import bug
  are distinguished. One residual ambiguity: if two *different* imported modules
  both define `helper`, the resolver attributes the call to the first definition
  found. Namespaced imports (`math.square`, via the reserved `as` clause) would
  remove even that.
- **Not incremental.** A full walk re-indexes every module (though parsing is
  cached). Fine at 100 modules; a project of thousands would want to reuse
  unchanged modules' cached indexes.
- **The map itself grows with the project.** For thousands of modules, tier 1
  should split — a routing map of module purposes only, with per-activity
  detail and the call graph demoted a tier.
