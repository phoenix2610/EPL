# TeamChat — a full-stack EPL application

A real-time team chat backend with **auth, rooms, and message history**, built
entirely in EPL to exercise the whole stack: `.EP` backend logic, `.EPDB`
persistence, `.EPF` frontends, imports, and the workspace index.

13 source files, ~900 lines, no SQL and no external dependencies.

## Architecture

```
              ┌─────────────── ui/ (.EPF, frontend) ───────────────┐
              │  login.EPF     chat.EPF        dashboard.EPF        │
              │  (auth form)   (rooms+msgs)    (LIVE db metrics)    │
              └────────────────────────┬────────────────────────────┘
                                       │  JSON actions
              ┌────────────────────────▼────────────────────────────┐
              │  server.EP  — JSON request router / socket daemon    │
              └───┬──────────┬───────────┬───────────┬───────────────┘
        imports   │          │           │           │
              ┌───▼───┐  ┌───▼───┐  ┌────▼────┐  ┌───▼──────┐
              │auth.EP│  │rooms  │  │messages │  │presence  │   (.EP backend)
              └───┬───┘  └───┬───┘  └────┬────┘  └───┬──────┘
        imports   │          │           │           │
              ┌───▼──────────▼───────────▼───────────▼───┐
              │  lib/  validate · text · timeutil · crypto│   (.EP libraries)
              └───────────────────┬───────────────────────┘
                                  │  save into / records in
              ┌───────────────────▼───────────────────────┐
              │  data/schema.EPDB  →  .epdata/*.jsonl        │   (.EPDB data)
              │  users · sessions · rooms · memberships ·    │
              │  messages · presence                         │
              └──────────────────────────────────────────────┘
```

Every module is documented with `describe` blocks, so `epl --index .` produces
a navigable `PROJECT.EPD` map plus an import-validated call graph.

## Files

| file | role |
|---|---|
| `lib/text.EP` | string helpers (clean, slug, split) |
| `lib/timeutil.EP` | ISO timestamp helpers |
| `lib/validate.EP` | input validation (imports text) |
| `lib/crypto.EP` | sha256 password hashing + tokens (via `run`) |
| `data/schema.EPDB` | table definitions + seed |
| `auth.EP` | register, login, sessions, logout |
| `rooms.EP` | create, list, join, membership |
| `messages.EP` | post, history, recent |
| `presence.EP` | online/offline status |
| `server.EP` | JSON router + socket daemon (imports all of the above) |
| `ui/login.EPF` | sign-in / sign-up page |
| `ui/chat.EPF` | chat screen (rooms + history + composer) |
| `ui/dashboard.EPF` | admin dashboard with **live** DB metrics |

## Run it

All commands run from this directory (the data store lives at `./.epdata`).

```bash
EPL=../../build/epl

# 1. initialise the database
$EPL data/schema.EPDB

# 2. drive a full multi-user session end-to-end
$EPL scenario.EP

# 3. generate the frontends (writes *.html and updates .epbind)
$EPL ui/login.EPF
$EPL ui/chat.EPF
$EPL ui/dashboard.EPF        # reads live counts from the database

# 4. build the project map + import-aware call graph
$EPL --index .
less PROJECT.EPD
```

`scenario.EP` registers two users, logs them in, creates a room, has them chat,
blocks a non-member from posting, and prints the history — all through the
`server.EP` JSON router, exactly as a networked client would.

## What this demonstrates

- **Imports**: `server.EP` pulls in four domain modules; each pulls in shared
  libraries. Transitive, de-duplicated, cycle-safe.
- **`.EPDB`**: six tables persisted as human-readable JSON Lines; queries filter
  by column name; deletes are durable.
- **`.EPF` over `.EPDB`**: the dashboard reads live counts and bakes them into
  static HTML.
- **`.epbind`**: every generated page is recorded in the build ledger.
- **Workspace index**: one `PROJECT.EPD` maps 13 files and validates all 40
  cross-module calls against declared imports (0 missing, 0 unresolved).

## Notes for readers of the EPL source

Two idioms this app follows, both consequences of how EPL evaluates:

- **Query parameters must not share a column's name.** In `where`, a record's
  columns are bound by name and shadow outer variables, so `find_user taking
  wanted` uses `where username is wanted` (not `... is username`).
- **Activity results are used via a temp variable** (`set x by f with a`), never
  inlined in a larger expression — activity calls are a statement form.
