# Page actions: pages that call the backend

A page (`.EPF`) can call backend activities (`.EP`) directly. The backend
lists the activities a page may call, each form or button names exactly one
of them, and `epl` checks the two against each other before anything runs.

## Backend: offer activities

```epl
import "shop.EP"
serve on port 8080 offering sell, revenue, low_stock
```

- The `offering` list is the whole API. Nothing else is reachable over HTTP.
- The operator opens the port with one line in `permissions.txt`:
  `allow serving on port 8080`.
- The server listens only on this computer (`127.0.0.1`).
- It serves the folder's pages and rebuilds each `.html` from its `.EPF`
  when the page is requested, so the data on it is current.

## Page: forms and buttons

```epl
make form "Sell" for sell
    input "wanted" labeled "Product"
    input "qty" labeled "Quantity"
    then refresh the page
!
make button "Which items are running low?" for low_stock then show the reply
```

- `for ACTIVITY` names the activity. It must be one the backend offers.
- Each `input "NAME"` uses one parameter name of that activity. The label is
  only display text.
- A button is for an activity that takes no inputs.
- After the reply, use one of:
  `then show the reply` (the default), `then refresh the page`, or
  `then go to "page.html"`.
- When an activity fails (`fail with …`), its message appears under the
  form.

## What is checked, and when

When an `.EPF` is built or `--check`ed, `epl` finds the one program in the
same folder that has `serve on port`, and refuses the page if:

| Mistake | Error |
|---|---|
| a typo in the activity name | `web.EP offers no 'sel' — did you mean 'sell'?` |
| the activity exists but isn't offered | `find_product exists, but web.EP doesn't offer it` |
| an input is missing | `form for sell is missing input "qty" (sell takes wanted, qty)` |
| an input doesn't match a parameter | `sell takes wanted, qty, not "price"` |
| a button for an activity that has inputs | `sell takes wanted, qty, so use a form …` |
| no backend in the folder, or more than one | names the problem and what to add |

`epl --check web.EP` also checks that every offered activity exists exactly
once in the program and its imports.

The running server enforces the same rules. Requests that break them are
refused with a JSON error and the activity is not run:

- an activity that isn't offered
- missing or extra inputs
- a request that isn't JSON
- a request from another website (checked through the `Origin` header)

Source files, data, `permissions.txt`, dotfiles and paths outside the folder
are never served.

`epl --index` lists offerings and page actions as callers, so changing an
activity shows which pages use it.

## Wire format

`POST /epl/ACTIVITY` with a JSON object of its inputs by parameter name.
The reply is `{"ok":true,"reply":VALUE}` or `{"ok":false,"error":"…"}`.

## Limits of this prototype

- One request at a time, and no login or sessions. It is meant for a single
  operator's machine.
- Inputs that look like numbers are sent as numbers, the way `provide` reads
  them, so a code like `007` arrives as `7`.
- Pages are rebuilt on every request, which costs a few milliseconds each.
