# EPL v1.10 — `.EPDB` Data Layer

> The third of the stack. `.EP` computes, `.EPF` presents, and now `.EPDB`
> persists — all in the same English syntax, one mental model, no SQL.

**New:** `make table`, `save into`, `records in`, `count records in`, `delete from`
**Changed:** `token.h`, `lexer.c`, `ast.h`, `parser.c`, `parser.h`, `interpreter.c`
**Store:** a `.epdata/` directory of JSON-Lines files next to the source

---

## 1. The model

A **record** is a set of named fields — internally the same `VAL_MAP` that
`parse json` produces. A **table** is a list of records, persisted as
**JSON Lines** (one record per line) under `.epdata/<table>.jsonl` beside the
source file. Because records are maps and a query returns a list of them, the
whole data layer composes with machinery EPL already has: `where` filters,
`size of`, `for each`, and `field "k" from record`.

Data keywords live in `LEX_EP`, so they work in both `.EP` (backend logic) and
`.EPDB` files. They are phrases, so `records`, `save`, and `table` remain
usable as ordinary variable names.

## 2. Operations

### Create a table
```epl
make table "users"          -- ensures the table exists; existing data untouched
```

### Insert
```epl
save into "users" with name as "alice", age as 30, tier as "gold"
```
Each `field as value` pair becomes a field of the new record. Values are full
expressions, so `save into "log" with at as now, level as "info"` works.

### Query — returns a list of record maps
```epl
set everyone as records in "users"
set adults   as records in "users" where age at least 18   -- filter by column
for each u in records in "users" where tier is "gold"
    show field "name" from u
!
```
Inside a `where`, columns are referenced by **bare name** (`age`, `tier`) — each
record's fields are bound as variables for the predicate, the way SQL's `WHERE`
sees column names.

### Count
```epl
show count records in "users"                          -- total
show count records in "users" where age at least 18    -- filtered
```

### Delete
```epl
delete from "users" where age less than 18   -- remove matching rows
delete from "users"                          -- clear the table
```

## 3. What the store looks like

`save into "users" …` produces plain, greppable JSON Lines:

```
.epdata/users.jsonl
  {"name":"alice","age":30,"tier":"gold"}
  {"name":"bob","age":17,"tier":"silver"}
```

It round-trips through the same `json_serialize` / `json_parse` as `to json` /
`parse json`, so JSON-hostile values are handled correctly — a field value
containing a comma or a quote (`"a, \"b\", c"`) is escaped on write and restored
on read, never corrupting the line format.

## 4. Full stack in one program

From `examples/membership/` — a library import, a persistent table, and
activities, together:

```epl
import "tiers.EP"                       -- reusable module (backend)

make table "members"                    -- data layer
save into "members" with name as "alice", tier as "gold"
save into "members" with name as "bob",   tier as "silver"

set revenue as 0
for each m in records in "members"
    set fee by tier_fee with (field "tier" from m)   -- imported activity
    update revenue as revenue plus fee
!
show "Gold members: " plus count records in "members" where tier is "gold"
show "Monthly revenue: " plus revenue
```
```
Gold members: 2
Monthly revenue: 75
```

## 5. Design notes and limits

- **Schemaless.** `make table` does not declare columns; records are just maps,
  so different rows may carry different fields. Simple and flexible; a schema/
  validation layer can come later.
- **Durability model.** Inserts append a line; deletes rewrite the file
  atomically (write to a temp file, then `rename`). A crash mid-write cannot
  leave a half-written table.
- **Whole-table operations.** A query loads the table into memory and a delete
  rewrites it. This is right for the thousands-of-rows scale EPL targets; it is
  not a B-tree, and there are no indexes, so it is not built for millions of
  rows or high write concurrency.
- **No `update` verb yet.** Change a row with `delete from … where …` followed
  by `save into …`. A dedicated `update records in … set …` is the natural next
  addition.
- **Composes with the cache.** DB work happens at runtime; the `.EPC` cache only
  stores the parsed program, so a cached program reads and writes data
  identically to a cold run (verified cold ≡ hot).
- **`size of records in "T" where …`** does *not* filter — `size of` binds
  tighter than the postfix `where`, so it counts the whole table. Use
  `count records in "T" where …` (which consumes the `where` directly) or the
  two-step `set xs as records in "T" where …` then `size of xs`.

## 6. Tests

`tests/epdb_test.sh` (15 cases, run by `make test`): persistence across runs,
JSONL store shape, query-all, numeric and string column filters, filtered count,
field access on records, delete-where durability, missing-table = empty,
delete-all, comma/quote round-trip, data words free as identifiers, and DB
correctness under the `.EPC` cache.
