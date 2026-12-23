# EPL v1.12: safe for small models, small machines

EPL is meant to be written and edited by a **small language model running on
a small business's own computer**, so that business data never leaves the
building. v1.12 targets the three things that setting needs:

- language features a model reaches for without thinking;
- a hard limit on what model-written code can touch;
- a runtime light enough for an ordinary laptop.

## Language: the missing pieces

| Need | v1.12 |
|---|---|
| change a list item | `update item 0 of scores as 90` |
| change a record field | `update field "city" of customer as "Pune"` (dotted paths work: `"ship.city"`) |
| empty containers | `empty list`, `empty record` |
| emptiness test | `x is empty`, `x is not empty` (null, `""`, `[]`, `{}`) |
| record keys | `keys of r`, `for each key in r`, `size of r` |
| text as characters | `item 2 of "hello"`, `for each letter in "hello"`; `size of` counts characters, not bytes |
| character codes | `code of "A"` → 65, `character with code 66` → `"B"` |
| hashing | `sha256 of TEXT` |
| randomness | `random token of 32`, `random number from 1 to 6` |

**`rounded to` now applies to the whole calculation** to its left, the way the
sentence reads:

```epl
show total divided by count rounded to 2          -- rounds the division
show "Average: " plus total divided by count rounded to 2
```

It stops at the last piece of text, so the second line still rounds only the
number. Before, it rounded just `count` and then divided by the resulting
text. A real dashboard in this repo showed `inf` because of that.

## Permissions: the operator decides, not the model

With no setup, a program can only read and write its own folder. Shell
commands, network, sockets, environment variables and files anywhere else
each need a line in `permissions.txt`, which only the operator edits:

```text
allow reading files in ~/Documents/invoices
allow running "pdftotext"
allow network to localhost:11434
```

- A refused operation is a catchable error that names the exact line to add.
- Programs can never write `permissions.txt`.
- Paths are checked after resolving `..` and symlinks.
- A named-command grant refuses shell metacharacters.
- A rule EPL can't parse stops the program before it starts.
- `epl --permissions app.EP` prints the effective rules.

Full guide: [Permissions.md](Permissions.md).

Two existing holes are closed along the way:

- `serve on socket PATH` used to delete whatever file was at PATH before
  binding. It is now subject to the socket permission.
- The TeamChat example built shell commands out of passwords, so a password
  containing `'` could run commands. It now uses the native `sha256 of` and
  `random token of` and needs no shell access.

## Errors a small model can act on

Eval runs with a 1B model showed the model repeating the same mistake after
seeing `Unexpected token at start of statement`. Parse errors now say what to
write:

```text
EPL has no "print" statement; write: show VALUE
EPL has no "=": write: set x as VALUE (or update x as VALUE to change it)
EPL has no "def" statement; write: to NAME taking A, B   (then the body, then a line with just !)
a statement can't start with the name "gcd". To call an activity write: set RESULT by gcd with ARG
I can't read "of" here: the statement before it on this line was already complete
```

Runtime errors are just as specific:

- `there is no item 5: it has 2 items, numbered 0 to 1`
- `'size of' needs text, a list or a record, but got a number`

Several operations that used to return `null` silently now raise errors
instead: `item N of` out of range, `for each` over a number, and `total of`
on text.

## Engine

| | v1.11 | v1.12 |
|---|---|---|
| peak RAM, 20,000-line program | 583 MB | **47 MB** |
| lex + parse, 20,000 lines | 291 ms | 51 ms |
| 3M-iteration loop | 400 ms | 234 ms (CPython: 252 ms) |

The causes and fixes are covered in
[`benchmarks/RESULTS.md`](../benchmarks/RESULTS.md). Every change was
verified under AddressSanitizer and UBSan.

## Measuring it

`eval/run.py run --provider ollama --model gemma3:4b` runs the 42-task eval
against a local model, with no API key and no data leaving the machine.
