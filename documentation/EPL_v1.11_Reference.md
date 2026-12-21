# EPL v1.11 — Complete Language Reference

> A single, self-contained reference. It assumes **no** knowledge of any prior
> version. Read start to finish and you will know what EPL is, how to write it,
> what every construct does, and — in the most depth — how its English-native
> database (`.EPDB`) works, which is the most original part of the system and
> the reason the language exists in the shape it does.

---

## 0. What EPL is

**EPL (English Programming Language)** is a general-purpose language whose
source code reads as ordinary English sentences, compiled and run by a single
self-contained **C binary** (`epl`) with **zero runtime dependencies** — no
VM, no interpreter runtime to install, no libraries to link. You write
`set total as price plus tax`, not `total = price + tax`.

### The animating idea: LLM-first

EPL is designed **LLM-first**. The expected author and reader of EPL code is a
language model, not only a human. Two consequences drive nearly every design
decision in this document:

1. **Closeness to English.** A model reasons best over natural language, which
   is what it was trained on. The more a construct reads like an intention
   stated in English, the more reliably a model can write and modify it.
2. **Economy of context.** Every keyword is a line of specification a model must
   hold in its context to emit correct code; every exposed performance concept
   steals reasoning budget from the actual problem. So the language keeps its
   vocabulary small and pushes complexity **into the engine, never into new
   syntax.** The clearest example is the database (§16): it added an O(1) index
   in v1.11 without adding a single new word to the language.

### The four file types (one mental model)

EPL is a small stack of file extensions that share **one syntax and one
compiler**. You never switch languages moving between them.

| Extension | Role | Verb it embodies |
|-----------|------|------------------|
| `.EP`  | Backend logic — computation, activities, control flow | *computes* |
| `.EPF` | Frontend — compiles English into HTML/CSS/JS (and 3D) | *presents* |
| `.EPDB`| Data layer — declares tables and seed data | *persists* |
| `.EPD` | Semantic index — a token-efficient map of a codebase's `describe` blocks | *documents* |

Plus one build artifact:

| `.EPC` | A cached, pre-parsed AST written next to a source file so re-runs skip lexing/parsing. Pure speed; never changes behavior. |

Everything below is one language. A `.EPF` page can run `set total as a plus b`
in the middle of laying out a chart; a `.EPDB` file is just `.EP` with data
declarations; the same `where` filter works on an in-memory list and on a table.

---

## 1. Running EPL

```bash
epl program.EP              # run a backend program
epl dashboard.EPF           # compile a frontend to HTML/CSS/JS next to it
epl schema.EPDB             # run a data-definition file (creates .epdata/)
epl                         # start the interactive REPL

# Toolchain flags
epl --describe file.EP      # emit file.EPD (semantic index of describe blocks)
epl --index .               # build a workspace-wide PROJECT.EPD (call graph)
epl --cache-status file.EP  # report whether the .EPC cache was hit
epl --no-cache file.EP      # ignore and do not write the .EPC cache
EPL_NO_CACHE=1 epl file.EP  # same, via the environment
```

**The extension selects the vocabulary.** `.EP` and `.EPF` have *different*
reserved-word sets (see §20). Display words (`chart`, `page`, `section`, `star`)
are keywords only inside `.EPF`; in `.EP` they are ordinary identifiers. This is
why `set section as "intro"` is valid logic but `section "intro"` lays out a UI
block in a page.

**Environment variables**

| Variable | Effect |
|----------|--------|
| `EPL_DATA` | Absolute path to the data root for `.EPDB` storage (overrides the default `./.epdata`). |
| `EPL_NO_CACHE` | Disables the `.EPC` parsed-AST cache. |

---

## 2. Lexical structure

### Comments
```epl
# single-line comment
### 
multi-line comment
spanning several lines
###
```

### Literals
- **Number** — `42`, `19.99`, `-3` (IEEE double internally; printed without a
  trailing `.0` when integral).
- **String** — `"hello world"`, with escapes `\"`, `\n`, `\t`, `\\`, and
  `\uXXXX` (including surrogate pairs).
- **Boolean** — `true`, `false`.
- **Null** — `null`.
- **List** — `[85, 92, 78]`, `["a", "b"]`, may nest.

### Identifiers
Lower-case words: `salary`, `user_name`, `total`. Many former keywords are free
as identifiers in `.EP` (`status`, `type`, `value`, `id`, `class`, `node`,
`user`, `input`, `line`, `table`) — see §20.

### The block terminator `!`
Blocks (activity bodies, `if`, loops, `section`, `row`, `canvas3d`) close with a
single `!` on its own token, not with indentation or `end`:
```epl
if score at least 60 then
    show "pass"
!
```

### Length limits (from the live source)
| Limit | Value | Applies to |
|-------|-------|-----------|
| `MAX_TOKEN_LEN` | 1024 | raw text of any single token (a string literal). Over-long literals raise a **lexer error** rather than being silently clipped. |
| `MAX_TEXT_LEN`  | 512 | user-visible text stored on AST nodes (titles, labels, string literals). |
| `MAX_IDENT_LEN` | 128 | identifiers, color hex, ids, type names. |

To inject a block of HTML/CSS/JS larger than a token in `.EPF`, split it across
several sequential `paragraph` calls (§17).

### Multi-word phrases
Many operators are English phrases (`divided by`, `at least`, `is not`,
`is any of`, `read file`, `serve on socket`). The lexer matches the **longest
phrase first**, then falls back to single words, then to identifiers. This is
why phrase words like `records`, `save`, and `table` remain usable as plain
variable names — the phrase only triggers in its full form.

---

## 3. Values and types

| Type | Literal / origin | Notes |
|------|------------------|-------|
| Number | `42`, `3.14` | double precision |
| String | `"text"` | |
| Boolean | `true` / `false` | |
| Null | `null` | |
| List | `[1, 2, 3]` | heterogeneous allowed |
| **Map / Record** | `parse json "{...}"`, or a table row | named fields; the same internal `VAL_MAP` underlies JSON objects **and** database records — this unification is central to §16 |
| Graph | `graph` | nodes + edges, BFS routing (§13) |

`is a number`, `is a string`, `is a boolean`, `is a list` test a value's type
(§8).

---

## 4. Variables

```epl
set name as "Phoenix"       -- bind a new variable
update name as "Tathya"     -- reassign an existing one
show name                   -- Tathya
```

- `set X as <expression>` — evaluates an expression and binds it.
- `set X by <activity> with <args>` — **calls an activity** and binds its return
  value (§10). `by` is the call form; `as` reads a bare name as a value.
- `update X as <expression>` — reassigns.

---

## 5. Expressions & operators

### Arithmetic
`plus`, `minus`, `times`, `divided by`, `modulo`, `power of`. (`+` is also
accepted for addition/concatenation.)
```epl
set a as 10 divided by 2        -- 5
set b as 3 plus 4               -- 7
set c as "cat" plus "enation"   -- concatenation → "catenation"
```
Division by zero **raises a catchable error** (§11).

### Comparison
`is` / `equals`, `is not` / `not equals`, `greater than`, `less than`,
`at least` (≥), `at most` (≤).
```epl
if score at least 90 then ... !
if amount is greater than balance then ... !
```
Numeric comparisons on non-numbers yield `false`. Equality (`is`) compares by
value; a number and its string form compare equal (`18` ≡ `"18"`).

### Logical
`and`, `or`, `not`.

### Membership & quantifiers
`is any of`, `is none of` — against comma-separated values or a list.
```epl
if tier is any of ["gold", "platinum"] then ... !
```

---

## 6. Collections

### Lists
```epl
set scores as [85, 92, 78, 95]
show item 0 of scores          -- 85   (0-based indexing)
show size of scores            -- 4
show length of scores          -- 4    (synonym)
```

### Smart-collection operations
Aggregate directly in English:
```epl
show total of scores
show average of scores
show maximum of scores
show minimum of scores
show sorted scores
show reversed scores
```

### The `where` filter
`where` filters a collection with a predicate; inside it, each element is
referenced directly:
```epl
set passed as scores where score at least 90     -- [92, 95]
```
For **records**, `where` binds each row's fields by bare name — the same filter
serves both a plain list and a database query (§16). ⚠️ Precedence: `size of`
binds tighter than a postfix `where`. `size of records in "T" where …` counts
the **whole** table; use `count records in "T" where …` or split into two steps.

---

## 7. Strings & number formatting

### String operations
```epl
set parts as "a,b,c,d" split by ","      -- ["a","b","c","d"]
set joined as parts joined by ", "        -- "a, b, c, d"
show name in uppercase
show name in lowercase
show "  hi  " trimmed                      -- "hi"
show text with "old" replaced by "new"
show name starts with "Ph"                 -- boolean
show name ends with "ix"                   -- boolean
show name contains "oen"                   -- boolean
```

### Number formatting
```epl
show price as currency          -- $19.99
show ratio as percentage        -- 42%
show pi rounded to 2            -- 3.14
```

---

## 8. Type checking
```epl
if value is a number then ... !
if value is a string then ... !
if value is a boolean then ... !
if value is a list then ... !
```

---

## 9. Control flow

### Conditionals
```epl
if score at least 90 then
    show "A"
otherwise if score at least 60 then
    show "Pass"
otherwise
    show "Fail"
!
```
`otherwise` chains `else if`; a final bare `otherwise` is the `else`. `else` is
also accepted.

### While
```epl
while count less than 10
    update count as count plus 1
!
```

### Repeat
```epl
repeat 3 times
    show "tick"
!

repeat 5 times with i          -- counter i is 0-based
    show "Step " plus i
!

repeat indefinitely            -- until a break
    if done then break !
!

repeat until ready
    ...
!
```

### Counted for
```epl
for total from 1 to 5
    update sum as sum plus total
!
for i from 10 down to 1
    show i
!
```

### For-each
```epl
for each item in numbers
    show item
!
```

### Jumps
`break`, `continue`, and `return` (inside activities).

---

## 10. Activities (functions)

```epl
describe divide as "Divides a by b safely"   -- optional documentation (§18)
to divide taking a, b
    check that b is not 0
    return a divided by b
!

set result by divide with 10 and 2           -- 5
```

- `to NAME taking p1, p2, …` — defines an activity with **named parameters**,
  scoped to the body, unlimited in count.
- **Calling:** `set VAR by NAME with ARG and ARG and …`. Arguments are separated
  by `with`, `and`, or `from`.
- **`by` vs `as`:** `set x by greet` *calls* `greet`; `set x as greet` reads it
  as a value (works only for zero-arg activities — prefer `by` for calls).
- **Arity is checked at call time**; a mismatch raises a catchable error.
- Zero-parameter and inline one-liner forms:
```epl
to greet, return "hi"!
to square taking n, return n times n!
set g by greet
set s by square with 7                       -- 49
```
There is **no** implicit `x, y, z` parameter binding — parameters are always
named.

---

## 11. Error handling

```epl
attempt
    set config as read file "~/app/config.json"
if fails then
    show "Could not load config: " plus error message
!
show "alive"      -- always reached; a caught error does not stop the program
```

- `attempt … if fails then … !` catches any error raised in the block.
- `error message` returns the message of the most recent error.
- `fail with "reason"` raises your own error.
- `check that <condition>` asserts; a false condition raises.
- **Caught errors are quiet** (nothing goes to stderr; the handler decides what
  to report). **Uncaught errors print and stop** execution.

Operations that raise: division by zero; failed `read file` / `write` / `append`
/ `delete file` (carrying `strerror`); non-zero `run` exit; socket/HTTP failures;
malformed `parse json`; missing JSON field; unknown activity; arity mismatch;
failed `check that`; over-long string literal (lexer).

---

## 12. JSON

A real recursive-descent parser with a native map type (nesting to depth 128,
full escape and surrogate-pair handling).

```epl
set doc as parse json "{\"person\":{\"name\":\"tathya\",\"tier\":2},\"tags\":[\"a\",\"b\"],\"ok\":true}"

show field "person.name" from doc   -- tathya  (dotted path)
show field "tags.0" from doc        -- a       (array index in path)
show field "ok" from doc            -- true
show to json doc                    -- serialize back; key order preserved
```

- `parse json "<string>"` → a record/map (or list).
- `to json <value>` → compact JSON string, correctly escaped.
- `field "key" from <map>` → a field; **dotted paths** descend (`user.name`,
  `items.0.title`). A literal key containing dots wins over splitting.
- `field "key" from json <raw string>` parses on the spot (backward-compatible
  one-shot form).

Records produced by `parse json` are the *same type* as database rows — which is
why the data layer needed no separate serialization format (§16).

---

## 13. Graphs

```epl
set g as graph
link customer to store in g
link store to warehouse in g
set path as route from customer to warehouse in g   -- BFS shortest path
show path
show connected to customer in g                     -- every node reachable from customer
```

`graph` creates a graph value; `link A to B in g` adds an edge; `route from A to
B in g` returns the BFS path; `connected to A in g` lists the nodes reachable
from A (test one with `(connected to A in g) contains "B"`).

---

## 14. System runtime (POSIX-native, implemented in C)

### Files (paths support `~` expansion)
```epl
set content as read file "~/logs/chat.jsonl"    -- whole file → string
write content to file "/tmp/out.txt"             -- overwrite/create
append entry to file "~/logs/history.jsonl"      -- append a line
set exists as file exists "/tmp/app.sock"        -- boolean (access F_OK)
delete file "/tmp/old.sock"
```

### Shell
```epl
set volume as run "wpctl get-volume @DEFAULT_AUDIO_SINK@"   -- capture stdout
execute "notify-send done"                                  -- fire-and-forget, silent
```
`run` is an expression returning stdout (trailing newline stripped); a non-zero
exit raises. `execute` runs silently and returns nothing.

### Environment & time
```epl
set key as get env "API_KEY"     -- getenv; null if unset
set ts as now                    -- ISO-8601 string, e.g. "2026-06-06T02:31:00"
sleep 2                          -- pause N integer seconds
```

### Unix sockets (IPC client)
```epl
set reply as send json payload to socket "/tmp/service.sock"
```
Connects, sends `json + "\n"`, reads to newline, returns the response.

### HTTP POST (raw TCP, no libraries)
```epl
set response as post json body to "http://localhost:11434/api/generate"
```
Parses host/port/path, writes an HTTP/1.1 POST with
`Content-Type: application/json`, strips response headers, returns the body.
30-second timeout. `https://` is not supported (no TLS) and raises.

### Socket server (daemon mode)
```epl
to handle_connection taking request
    set action as field "action" from json request
    if action is "ping" then
        reply with "{\"pong\":true}"
        return
    !
    reply with "{\"ok\":true}"
!

serve on socket "/tmp/service.sock" using handle_connection   -- loops forever
```
`serve on socket … using ACTIVITY` binds each incoming message to `request`,
calls the activity, and the activity writes back with `reply with VALUE`.
`reply with` outside a `serve` handler is a no-op. `send json`/`post json` are
blocking (a slow call blocks the serve loop).

---

## 15. Imports / modules

```epl
import "tiers.EP"               -- path relative to the importing file
import "lib/strings.EP"
import "/abs/path/shared.EP"    -- absolute allowed
import "math.EP" as math        -- alias parsed & reserved; not yet enforced
```

**Import is declarative — definitions in, side effects out.** Loading a module
registers:
- every `to …` **activity definition**, and
- every top-level `set X as <literal>` **constant** (number, string, boolean,
  list of literals).

It runs **nothing else** — a module's top-level `show`, loops, calls, or
`serve` do **not** execute on import. (This is the opposite of Python. It is
chosen so a module is safe to import no matter what its author left at the top
level — which matters when a model assembles code from files it did not write.)

- **Resolution:** relative paths resolve against the importing file; a module's
  own imports resolve against *its* directory. Paths are canonicalized
  (`realpath`).
- **Loaded once:** a repeat import is a no-op, so diamonds load shared modules
  once. **Cycles terminate** (path recorded before walking; depth capped at 128).
- **Errors** are catchable (`attempt … import … if fails …`); an uncaught failed
  import prints and continues.
- **Flat namespace:** imported names land in global scope; a later `import`
  wins on a name clash. Put imports at the top (statements run top to bottom).

---

## 16. THE CENTER — the `.EPDB` data layer

> This is the most original part of EPL and the clearest expression of its
> LLM-first philosophy: a database whose **query language is English**, whose
> **storage is human-readable**, and whose **performance lives entirely in an
> invisible engine** — so the person (or model) writing a query never learns a
> query language, a schema language, or an indexing API. It is the section to
> read if you read only one.

### 16.1 The model

- A **record** is a set of named fields — internally the *same* `VAL_MAP` that
  `parse json` produces (§12). There is no separate ORM type.
- A **table** is a list of records, persisted as **JSON Lines**: one JSON object
  per line in `.epdata/<table>.jsonl`, next to your source (or under `$EPL_DATA`).
- Because a record is a map and a query returns a **list of maps**, the data
  layer composes with machinery the language already has: `where` filters,
  `size of`, `for each`, `field "k" from record`, `to json`. Nothing about the
  database is a special case.

The store is deliberately readable:
```
.epdata/users.jsonl
  {"username":"alice","age":30,"tier":"gold"}
  {"username":"bob","age":17,"tier":"silver"}
```
It round-trips through the same `json_serialize`/`json_parse` as `to json` /
`parse json`, so a value containing a comma or a quote is escaped on write and
restored on read — the line format never corrupts.

### 16.2 The entire query surface — four verbs, and no fifth

The whole database is these four phrases. This is the point: the vocabulary is
frozen small on purpose (§0), so a model needs almost no context to use it
correctly, and there is no SQL, no DDL, no index API to learn.

**Create a table** (idempotent; existing data untouched):
```epl
make table "users"
```

**Insert** — each `field as value` pair becomes a field; values are full
expressions:
```epl
save into "users" with username as "alice", age as 30, tier as "gold"
save into "log" with at as now, level as "info"
```

**Query** — returns a list of record maps; columns are referenced by **bare
name** inside `where`:
```epl
set everyone as records in "users"
set adults   as records in "users" where age at least 18
for each u in records in "users" where tier is "gold"
    show field "username" from u
!
```

**Count**:
```epl
show count records in "users"                       -- total
show count records in "users" where tier is "gold"  -- filtered
```

**Delete**:
```epl
delete from "users" where age less than 18   -- remove matching rows
delete from "users"                          -- clear the table
```

There is intentionally **no `update` verb**. Change a row with `delete from …
where …` followed by `save into …`. (A dedicated `update records in … set …` is
the natural next addition; if it is ever added, note the index freshness caveat
in §16.6.)

### 16.3 A full-stack example

From `examples/membership/` — an imported library, a persistent table, and a
computation, all one program:
```epl
import "tiers.EP"                     -- reusable activity: tier_fee

make table "members"
save into "members" with name as "alice", tier as "gold"
save into "members" with name as "bob",   tier as "silver"
save into "members" with name as "carol", tier as "gold"

set revenue as 0
for each m in records in "members"
    set fee by tier_fee with (field "tier" from m)
    update revenue as revenue plus fee
!
show "Gold members: " plus count records in "members" where tier is "gold"
show "Monthly revenue: " plus revenue
```
```
Gold members: 2
Monthly revenue: 75
```

### 16.4 The v1.11 innovation — an invisible offset index (O(1) point queries)

**The problem.** In the baseline design every query — `records in "T" where …`,
`count records in "T" where …`, and every `delete` — calls `db_load_all`, which
`fopen`s the file and `json_parse`s **every line, every time**. A lookup is not
merely O(n); its dominant cost is re-*parsing* the whole table on each call. For
a long-lived process (a chat server answering thousands of requests) that is
ruinous.

**The fix, stated as a principle.** *Performance goes into the engine, never
into the syntax.* v1.11 adds an in-memory index that makes the common point
query O(1) — and adds **zero** new keywords. The `.EP` author writes the exact
same four verbs; the engine recognizes an indexable query and serves it from a
hash index instead of a scan.

**How it works.** For a query shaped `records in "T" where <col> is <value>`
(and the `count` form), the engine keeps, for the process lifetime, an in-memory
hash index per indexed column:

```
   <canonical column value>  →  [ byte offsets of the matching lines ]
```

built by scanning the file **once**. A lookup then hashes the probe value,
seeks to each candidate line's byte offset, parses **that single record**, and
confirms it with the language's own equality (`val_equals`). Because every
candidate is re-parsed and re-checked, the index can only ever *skip rows it has
proven cannot match* — the set of rows returned is byte-for-byte identical to
what the full scan would return. The index is a pure accelerator, never a change
in meaning.

**Recognizing the query without new syntax.** Real queries read
`where username is wanted`, where `username` is a column and `wanted` is a
caller's variable — both are bare identifiers in the syntax tree. The engine
disambiguates them the way English does: the **column** is the operand *not*
bound in the current scope; the **probe** is the operand that is a literal or a
variable that *is* bound. So `where username is wanted`, `where username is
"alice"`, and `where "alice" is username` are all recognized; anything compound
(`and`/`or`, ranges, function calls) falls through to the ordinary scan, which
is always correct.

### 16.5 Deliberate space/time balance

The index is built to **never cost more memory than the data it indexes** — a
1TB-store fear was explicitly designed against:

- **Offsets, not rows.** The index stores an 8-byte file offset per row, plus a
  short key string — it does **not** cache parsed records. A lookup parses
  exactly the matching lines. For ~1M rows an index is tens of MB (~0.65× the
  on-disk data), versus several times that for a parsed-row cache.
- **Bounded columns.** At most **3 columns per table** are indexed, evicted
  least-recently-used. A fourth distinct indexed column reclaims the coldest.
- **Only string/integer columns** are indexed (the realistic key columns —
  ids, usernames, slugs, statuses). Float/list/map columns fall back to scan.
  This also keeps every key's canonical form consistent with equality, so the
  index never produces a false miss.
- **Disk stays ~1× the data.** The index is **memory-only** — nothing is written
  to disk, so `.epdata/*.jsonl` remains the single, human-readable source of
  truth. There are no on-disk index files to corrupt or keep in sync.

### 16.6 Freshness and correctness

- **Freshness is detected by `(size, mtime)`.** An **insert** appends to the
  file (the file grows) → the engine extends the index from the previous
  end-of-file. A **delete** rewrites the file (size changes) → the engine
  rebuilds the affected indexes on the next query. Between mutations, a fresh
  index is reused with no rescan.
- This relies on **inserts being append-only** (they are). If a future in-place
  `update` verb is added, the freshness heuristic must be revisited.
- **Durability:** inserts append a line; deletes write to a temp file and
  `rename()` into place, so a crash mid-write cannot leave a half-written table.

### 16.7 Measured effect

On a 50,000-row table, doing 2,000 point lookups in one process:

| Workload | With index | Without (scan each time) |
|----------|-----------|--------------------------|
| 2,000 × `where username is …` | **0.098 s** | 105.6 s |

~**1000×**. The honest caveat: a **single** query is slightly *slower* with the
index, because the index must be built once (one O(n) scan) before it can pay
off. The win is entirely in the many-query, long-lived-process case — which is
exactly the server workload EPL's data layer targets. A one-shot script that
queries a table once gains nothing from the index and loses the build cost.

### 16.8 Honest limits

- **Point-equality only, for now.** The index accelerates `where <col> is
  <value>`. Range predicates (`age at least 18`), compound conditions, and
  full-table scans still load and scan; they are correct but O(n). A byte-capped
  in-memory scan cache for those is the designed next tier (not yet built).
- **Deletes remain O(n)** rewrites by design (reads vastly outnumber deletes).
- **Schemaless.** `make table` declares no columns; rows may carry different
  fields. Flexible, but there is no constraint/validation layer yet.
- **Single-writer.** Atomic rename protects one writer; it is not built for
  high write concurrency across processes. Between queries a long-lived reader
  may serve slightly stale data until its next `(size, mtime)` check.
- **Scale.** This is a document store for the thousands-to-low-millions-of-rows
  scale, not a B-tree engine with a query planner, joins, or transactions.

### 16.9 `.EPDB` files

A `.EPDB` file is `.EP` with data-definition intent — it declares tables and
seed data, and initializes the store for a fresh deployment:
```epl
describe schema as "TeamChat schema: users, sessions, rooms, memberships, messages"

make table "users"
make table "rooms"
save into "rooms" with slug as "general", name as "General", owner as "system", created as "2026-01-01T00:00:00"
show "Schema initialised."
```
Data keywords work in both `.EP` and `.EPDB`; the extension is a convention that
marks a file as the data-definition layer of a project.

---

## 17. The `.EPF` frontend

`.EPF` compiles English into responsive HTML/CSS/JS (and WebGL 3D) using the
**same compiler** as `.EP`. `codegen.c` intercepts frontend AST nodes and emits
HTML5 + Chart.js/Three.js. You can run ordinary EPL computation between UI
statements.

### Page setup
```epl
describe dashboard as "A.R.E.S. Command Nexus"        -- global <title>
make page saved as "index.html" styled as "dark"      -- start a page
```
Each `make page` opens a new HTML file; subsequent UI statements write into it.

**`.epbind` orphan sweeping:** the `.epbind` manifest tracks every asset a
`.EPF` generates. Delete or rename a page in the script and the stale HTML/CSS/JS
is removed on the next compile — no directory clutter.

### Layout
```epl
section "Global Metrics"
    row
        # components align horizontally, wrap responsively
    !
!
```
`section "<title>"` groups components; `row` is a responsive flex/grid; both
close with `!`. Also: `divider`, `spacer`.

### Typography (and raw injection)
```epl
heading "Overview"          -- <h2>
subheading "Details"        -- <h3>
bold "Important"            -- <strong>
paragraph "Some text."     -- <p>
```
`paragraph` does **not** escape HTML, so it doubles as an injection point for
`<style>`, `<script>`, or raw `<div>` blocks. Split large injections across
multiple `paragraph` calls (token length limit, §2).

### Data widgets
```epl
make stat "Active Nodes" from total_nodes
make table from employee_names titled "Active Roster"
make bar chart for x axis as months and y axis as revenue titled "Q1 Revenue"
make line chart for x axis as days and y axis as signups titled "Growth"
make pie chart for ...
make report for dataset titled "Full Report"
```
Charts compile native EPL lists into Chart.js; tables/reports render lists as
responsive HTML.

### Native 3D (Three.js)
```epl
make canvas3d
    orbital "EarthOrbit" radius 100 color "#4ade80" speed 0.05
    task node "Satellite_1" orbit "EarthOrbit" angle 45 color "#ffffff"
    link node "Satellite_1" to "Satellite_2" color "#ff0000"
!
```
`make canvas3d` initializes a scene/camera/renderer; `orbital` draws a glowing
ring; `task node` places an interactive sphere on a ring; `link node` connects
two moving nodes with a live line. Backgrounds: `void`, `space`.

### HTML/DOM primitives
`div`, `span`, `button`, `image src "url"`, `input`, with attributes `id`,
`class`, `src`, `onclick`, `type`, `placeholder`, `value`.

### EPF v2 components & design systems
Higher-level building blocks compile to complete, styled sections:
`make navbar`, `make hero`, `make gallery`, `make form`, `make modal`,
`make footer`, plus `content section`, `overlay card`, `nav link`,
`action button`, `left column` / `right column`, `item list`, `feature image`,
`price badge`, `submit button`, `guest picker`, `date picker`, and interaction
verbs `on click`, `open modal`, `show loading`. Modifiers include `branded`,
`eyebrow`, `accented`, `dimmed`, `frosted`, `numbered`, `columns`, `offset`,
`tagline`, `copyright`. `use design system` sets primary/secondary/background/
fonts for the whole page.

---

## 18. `.EPD` semantic index & workspace index

Every activity, table, or module can carry a `describe` block:
```epl
describe divide as "Divides a by b safely"
to divide taking a, b
    ...
!
```

- `epl --describe file.EP` emits `file.EPD` — a compact, token-efficient index
  of every `describe` block (name, line range, description, parameters, and the
  runtime verbs it uses). This is meant to be read by a model *before* it edits
  a file, so it understands the contract without loading the whole source.
- `epl --index .` builds a workspace-wide `PROJECT.EPD` with a **call graph**.
  Because imports are precise (§15), it distinguishes a real cross-module
  dependency from a missing-import bug and flags a call to a defined-but-
  unimported activity with the exact `import` line to add.

---

## 19. `.EPC` parsed-AST cache

Running `program.EP` writes `program.EPC` beside it; later runs load the parsed
AST and skip lexing/parsing entirely.

**The cache may change how fast a program starts. It may never change what it
does.** A cache is used only if all of these match: `"EPLC"` magic, format
version, an `ast.h` layout fingerprint, source size, source mtime, and an exact
end-of-stream. Any mismatch silently falls back to a normal parse and rewrites
the cache — a stale, truncated, corrupt, or foreign `.EPC` can only cost time,
never correctness. Writes go to a temp file and are `rename()`d into place.

The node serializer is **generated** from `ast.h` (`tools/gen_ast_serial.py` →
`ast_serial.inc`), and a `_Static_assert` fails the build if the table and the
enum disagree — so editing the AST automatically invalidates every stale cache
rather than silently reading a wrong tree. Imports resolve at runtime from a
path string, so each file's `.EPC` is independently valid; editing a dependency
is picked up on the next run without touching the importer's cache. `.EPC` files
are build artifacts (git-ignored); `make clean-cache` removes them.

---

## 20. Reserved words & scoped vocabulary

`.EP` and `.EPF` have **separate** reserved-word sets, selected by file
extension. Display/layout/3D/HTML words (`chart`, `page`, `section`, `row`,
`star`, `core`, `radius`, `image`, `button`) are keywords **only in `.EPF`**; in
`.EP` they are free identifiers. Words freed for use as ordinary `.EP` variables
include `status`, `type`, `value`, `id`, `class`, `line`, `node`, `at`, `x`,
`y`, `z`, `user`, `input`, `table`, `record`, `save`. Phrase operators
(`read file`, `serve on socket`, `post json`, `get env`, `records in`) only
trigger in their full multi-word form, so their component words remain usable
as names.

---

## 21. Design philosophy & honest limits

**Philosophy.** English-native surface; one syntax across compute/present/
persist; a single zero-dependency C binary; performance pushed into the engine
so the language surface — and therefore the context a model must hold — stays
minimal. "No SQL" is a statement about the *syntax*, not the engine: the English
DSL is the product; what backs it is swappable and invisible.

**Limits, stated plainly.**
- The `.EPDB` store is a document store, not a database engine: point-equality
  is indexed (O(1) amortized); ranges, joins, transactions, and a query planner
  are not present. Single-writer concurrency model. Thousands-to-low-millions of
  rows, not billions.
- `import` is a flat namespace (aliases parsed but not enforced).
- HTTP is plaintext only (no TLS/`https://`); `serve`/`post`/`send` are blocking.
- `.EPF` `paragraph` does not escape HTML (deliberate injection point — handle
  untrusted input with care).
- Registering very many activities is O(n²) at load today (the `env_set` scan) —
  the next performance target after the DB index.

---

## 22. Version history

| Version | Focus | Key addition |
|---------|-------|--------------|
| v1.0 | Core | Interpreter, activities, loops, conditionals |
| v1.1 | Data | Smart collections, `where` filter |
| v1.2 | String | String ops, number formatting, type checks |
| v1.3 | Graphs | Graph structure, BFS routing |
| v1.4 | Frontend | `.EPF` engine, Chart.js, HTML dashboards |
| v1.5 | Semantics | `.EPD` index, `describe` blocks |
| v1.6 | 3D | `canvas3d`, orbital rings, Three.js output |
| v1.7 | DOM | HTML interpreter, multi-page manifest |
| v1.8 | System | File I/O, shell, sockets, HTTP, JSON, IPC daemon |
| v1.9 | Integrity | Named parameters, real errors, native JSON values, scoped keywords, test suite |
| v1.10 | Ecosystem | `import` modules, `.EPDB` data layer, `.EPC` parsed-AST cache, workspace `--index` |
| **v1.11** | **Data performance** | **Invisible in-memory offset index for `.EPDB` point queries — O(1) amortized lookups and counts, zero new syntax, memory-bounded, disk untouched** |

---

*Reference generated for EPL v1.11. Every construct above is drawn from the live
source tree (`build/*.c`, `build/*.h`), the test suite (`tests/cases/`), and the
worked examples (`examples/membership/`, `examples/teamchat/`).*
