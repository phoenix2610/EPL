# EPL LLM eval

EPL claims to be a language LLMs can write well. This directory tests that
claim: give a model the spec, give it programming tasks, run what it writes,
and count how often the output is right. The same model is scored on the same
tasks in Python for comparison.

## What is measured

- **42 tasks** in [`tasks.toml`](tasks.toml). Each is a small deterministic
  program: loops, recursion, text, lists, JSON, error handling, graphs.
  Each has a reference solution in both languages. CPython's output is the
  expected output, and `validate` proves that the EPL reference matches it.
- **EPL attempts** get [`../llms.txt`](../llms.txt) (the one-file spec) as the
  system prompt. **Python attempts** get only "write Python 3".
  The task text is identical for both.
- **Pass first try:** stdout matches exactly, ignoring trailing whitespace.
- **Pass after repair:** on failure, the model sees the exit status, stdout and
  stderr of its program (never the expected output) and may fix it,
  `--repairs` times (default 1). This measures how useful EPL's error messages
  are to a model.
- **Failure kinds:** wrong output, syntax error, runtime error, timeout, crash,
  no code block, refusal.
- **Tokens and cost**, per language, from the API's usage numbers.

`tokens` separately counts the reference solutions with the model's own
tokenizer. That answers "is EPL source shorter than Python?" directly.

## Running it

### With a local model (free, nothing leaves the machine)

This is the setting EPL is built for: a small model on the operator's own
computer. Any [Ollama](https://ollama.com) model works:

```bash
ollama serve &                               # if it isn't already running
python3 eval/run.py run --provider ollama --model gemma3:4b --jobs 1
```

- Requests use temperature 0 and an 8,192-token context. The default Ollama
  context (2–4k tokens) would silently cut off `llms.txt`.
- `--num-ctx` changes the context size, `--max-output` caps each reply, and
  `--think on|off` controls reasoning on thinking models such as qwen3.
- No API key is needed and the `anthropic` package isn't used.

### With Claude

```bash
cd build && make && cd ..                   # build epl
python3 eval/run.py validate                # free; also runs in `make test`

python3 -m venv eval/.venv
eval/.venv/bin/pip install -r eval/requirements.txt
export ANTHROPIC_API_KEY=...                # or `ant auth login`

eval/.venv/bin/python eval/run.py tokens    # token counts (count_tokens is free)
eval/.venv/bin/python eval/run.py run       # the eval; prints a cost estimate and asks first
```

Useful flags for `run`:

| flag | default | |
|---|---|---|
| `--model` | `claude-opus-5-5` | any Claude model id |
| `--effort` | `high` | `low` … `max` |
| `--tasks` | all | e.g. `fizzbuzz,gcd` for a cheap smoke test |
| `--langs` | `epl,python` | |
| `--repairs` | `1` | repair turns after a failure |
| `--jobs` | `8` | parallel conversations |
| `--yes` | | skip the cost prompt |

A full run is 84 conversations. On Opus 5.5 at `high` effort, expect a few
dollars. The script prints its estimate before spending anything.

Results land in `eval/results/<timestamp>-<model>/`:

- `summary.md`: the comparison table, ready to paste into the README.
- `results.jsonl`: every attempt, with its status, output and token counts.
- `programs/`: every program the model wrote, named `task.lang.attempt`.

## Safety

The programs come from a model, so they run inside
[bubblewrap](https://github.com/containers/bubblewrap):

- the whole filesystem is read-only except the program's own temp directory;
- there is no network access;
- each run gets a 10-second limit and 1 GiB of memory.

Without `bwrap` installed, `run` refuses to start unless you pass
`--no-sandbox`.

## Reading the results honestly

- The model has seen far more Python than EPL. A gap in Python's favour is the
  expected baseline. The interesting numbers are how close EPL gets with only
  `llms.txt`, and how much the repair turn closes the gap.
- Every EPL request also carries the spec (`tokens` reports its size). Prompt
  caching makes that cheap after the first request, but it is real context
  the Python attempts don't need.
- EPL rounds halves away from zero (`1157.625 rounded to 2` → `1157.63`). Python
  formats the underlying binary value (`1157.62`). The tasks avoid exact ties,
  so neither convention is penalised.
- Each EPL failure is a lead. Read `programs/*.epl.*` to see what the model
  tried, then decide whether the spec should explain it better or the language
  should accept it.

## Adding a task

Add a `[[task]]` to `tasks.toml` with `id`, `prompt`, `python` and `epl`, then
run `eval/run.py validate`. Keep tasks deterministic and say exactly what to
print. If a task can't be written in EPL at all, don't add it here: that's a
missing feature, so note it as one.
