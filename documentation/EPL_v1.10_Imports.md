# EPL v1.10 — Import / Module System

> The feature that turns a pile of `.EP` scripts into a codebase people can
> build on. Without it, "community libraries" is structurally impossible; with
> it, one module's activities are reusable from any other.

**New:** `import "path.EP"` statement
**Changed:** `parser.c`, `parser.h`, `interpreter.c`, `interpreter.h`, `ast.h`
**Tests:** `tests/import_test.sh` (10 cases)

---

## 1. Syntax

```epl
import "math_utils.EP"          -- path relative to the importing file
import "lib/strings.EP"
import "/abs/path/shared.EP"    -- absolute paths allowed
import "math_utils.EP" as math  -- optional alias (reserved; see §6)
```

An import brings the module's **activity definitions and literal constants**
into scope. After importing, call its activities exactly as if they were local:

```epl
import "math_utils.EP"

show "pi = " plus pi            -- constant from the module
set a by square with 5         -- activity from the module
show a                          -- 25
```

## 2. Semantics — definitions in, side effects out

Import is **declarative**. Loading a module registers:

- every `to …` **activity definition**, and
- every top-level `set X as <literal>` **constant** (numbers, strings, booleans,
  lists of literals).

It runs **nothing else** — a module's top-level `show`, loops, activity calls,
`serve on socket`, or entry block do **not** execute on import. A library can
therefore be a plain `.EP` file with a demo `show` at the bottom; importing it
takes the activities and ignores the demo.

This is the opposite of Python, where importing runs the module top to bottom.
The EPL rule is chosen so that a module is safe to import no matter what its
author left at the top level, which matters when an LLM is assembling code from
many files it did not write.

## 3. Resolution, cycles, and de-duplication

- **Relative paths** resolve against the importing file's directory; a module's
  own imports resolve against *its* directory, so nested libraries are portable.
- Paths are canonicalised (`realpath`), so `./a.EP` and `a.EP` are the same
  module.
- Each module is loaded **once**. A second import of the same module is a no-op,
  so **diamonds** (`app → a`, `app → b`, both `→ util`) load `util` once.
- **Cycles terminate**: the path is recorded before the module is walked, so
  `a → b → a` resolves without looping. (Depth is also capped at 128 as a
  backstop.)

## 4. Errors

A missing or unparseable module raises a normal EPL error, catchable like any
other:

```epl
attempt
    import "optional_plugin.EP"
if fails then
    show "plugin not available: " plus error message
!
```

An uncaught failed import prints the error and continues — it never crashes the
interpreter.

## 5. Interaction with the `.EPC` cache

Imports resolve at **runtime** from a path string, not at parse time. The
`NODE_IMPORT` node a file caches contains only that string. Therefore:

> **Each file's `.EPC` is independently valid.** Editing a dependency is picked
> up on the next run — the importer keeps using its own cache, while the
> dependency is reloaded and its *own* cache is invalidated by mtime.

This is why the cache needed no cross-file dependency tracking (the open
question left in `EPL_v1.10_EPC_Cache.md` §7). Runtime resolution closed it.
Verified: editing `dep.EP` changes the output of a cached `uses.EP` without
touching `uses.EPC`.

## 6. Design notes and limits

- **Flat namespace.** Imported names land in the global scope. If two modules
  define `helper`, the later import wins. The `as alias` clause is parsed and
  reserved for a future namespaced form (`math.square`) but is not yet enforced.
- **Definitions and literal constants only.** A module-level value that needs
  computation (`set total by expensive_sum with data`) is intentionally *not*
  imported, because importing must not run work. Expose such values through an
  activity instead.
- **Import at the top.** Statements execute top to bottom, so an activity must
  be imported before it is called. Put imports first.
- **ASTs are retained for the run.** A registered activity points into its
  module's parsed tree, so imported modules' ASTs live until the interpreter
  exits. Memory is bounded by the number of distinct modules, not by calls.

## 7. What this unblocks

- **The call graph is now precise (done).** `PROJECT.EPD`'s call graph validates
  each cross-module call against declared imports: a real dependency and a
  missing-import bug are distinguished, and a call to a defined-but-unimported
  activity is flagged with the exact `import` line to add. See
  `EPL_v1.10_Workspace_Index.md` §5.
- **Starter libraries.** A handful of first-party `.EP` libraries (string
  helpers, path utilities, HTTP wrappers) can now ship in the repo as the
  worked example of the pattern.
