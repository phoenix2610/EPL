#!/usr/bin/env python3
"""EPL LLM eval — can a model write correct EPL, compared with Python?

    eval/run.py validate              # reference solutions agree (no API, free)
    eval/run.py tokens                # token counts of the reference solutions
    eval/run.py run                   # the eval itself (calls the API, costs money)
    eval/run.py run --tasks fizzbuzz,gcd --langs epl --repairs 2

For `run`, each task goes to the model once per language. EPL attempts get
llms.txt as their system prompt; Python attempts get nothing extra. The
program the model writes is executed in a sandbox and its stdout compared with
the expected output. If it fails, the model is shown what its program printed
(exit status, stdout, stderr — never the expected output) and may repair it,
up to --repairs times.

Results go to eval/results/<timestamp>-<model>/: results.jsonl (one row per
task and language), summary.md, and every program the model wrote.
"""

import argparse
import json
import os
import re
import resource
import shutil
import subprocess
import sys
import tempfile
import time
import tomllib
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field, asdict
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EVAL = ROOT / "eval"
EPL = ROOT / "build" / "epl"
SPEC = ROOT / "llms.txt"
SPEC_PATH = SPEC
TASKS = EVAL / "tasks.toml"

RUN_TIMEOUT = 10
MEM_LIMIT = 1 << 30

PRICES = {
    "claude-fable-5-1": (10.00, 50.00),
    "claude-opus-5-5": (4.00, 20.00),
    "claude-sonnet-5-5": (2.00, 10.00),
    "claude-haiku-5-5": (0.10, 0.50),
}

LANGS = {
    "epl": {"fence": "epl", "suffix": ".EP", "name": "EPL"},
    "python": {"fence": "python", "suffix": ".py", "name": "Python"},
}

INSTRUCTIONS = (
    "Write a complete program for the task. It must print exactly the "
    "requested output to standard output and nothing else. Reply with the "
    "program in a single ```{fence} code block."
)

def system_prompt(lang):
    if lang == "epl":
        return (
            "You write programs in EPL, the English Programming Language. Its "
            "complete specification follows.\n\n<spec>\n"
            + SPEC_PATH.read_text()
            + "\n</spec>\n\n"
            + INSTRUCTIONS.format(fence="epl")
        )
    return ("You write Python 3 programs using only the standard library. "
            + INSTRUCTIONS.format(fence="python"))

def load_tasks(only=None):
    tasks = tomllib.loads(TASKS.read_text())["task"]
    if only:
        wanted = set(only.split(","))
        unknown = wanted - {t["id"] for t in tasks}
        if unknown:
            sys.exit(f"unknown task id(s): {', '.join(sorted(unknown))}")
        tasks = [t for t in tasks if t["id"] in wanted]
    return tasks

def sandbox_prefix(workdir, allow_unsandboxed):
    """Wrap a command so it cannot write outside workdir or use the network."""
    if shutil.which("bwrap"):
        return ["bwrap", "--ro-bind", "/", "/", "--dev", "/dev", "--proc", "/proc",
                "--bind", str(workdir), str(workdir),
                "--chdir", str(workdir), "--unshare-all", "--die-with-parent",
                "--new-session", "--"]
    if allow_unsandboxed:
        return []
    sys.exit("error: bubblewrap (bwrap) is needed to run model-written programs "
             "safely. Install it, or pass --no-sandbox to run them unconfined.")

def limit_resources():
    resource.setrlimit(resource.RLIMIT_AS, (MEM_LIMIT, MEM_LIMIT))
    resource.setrlimit(resource.RLIMIT_CPU, (RUN_TIMEOUT, RUN_TIMEOUT))

@dataclass
class RunResult:
    status: str
    exit_code: int
    stdout: str
    stderr: str

def normalise(text):
    return "\n".join(line.rstrip() for line in text.strip("\n").split("\n"))

def run_program(lang, code, expected, allow_unsandboxed, trusted=False):
    """Run one program. Model-written code runs sandboxed; trusted=True
    (the repo's own reference solutions) runs directly."""
    with tempfile.TemporaryDirectory(prefix="epl-eval-") as tmp:
        work = Path(tmp)
        src = work / ("main" + LANGS[lang]["suffix"])
        src.write_text(code)
        cmd = ([str(EPL), "--no-cache", str(src)] if lang == "epl"
               else [sys.executable, "-I", str(src)])
        try:
            prefix = [] if trusted else sandbox_prefix(work, allow_unsandboxed)
            for attempt in range(3):
                try:
                    r = subprocess.run(prefix + cmd,
                                       capture_output=True, text=True, cwd=work,
                                       timeout=RUN_TIMEOUT, preexec_fn=limit_resources,
                                       stdin=subprocess.DEVNULL)
                    break
                except OSError:
                    if attempt == 2:
                        raise
                    time.sleep(2)
        except subprocess.TimeoutExpired as e:
            out = e.stdout.decode(errors="replace") if isinstance(e.stdout, bytes) else (e.stdout or "")
            return RunResult("timeout", -1, out, "")

    if r.returncode < 0:
        status = "crash"
    elif r.returncode != 0:
        syntax = (("[EPL Error]" in r.stderr or "Parsing failed" in r.stderr)
                  if lang == "epl" else
                  ("SyntaxError" in r.stderr or "IndentationError" in r.stderr))
        status = "syntax_error" if syntax else "runtime_error"
    elif expected is not None and normalise(r.stdout) != normalise(expected):
        status = "wrong_output"
    else:
        status = "pass"
    return RunResult(status, r.returncode, r.stdout, r.stderr)

def cmd_validate(args):
    tasks = load_tasks(args.tasks)
    bad = 0
    for t in tasks:
        py = run_program("python", t["python"], None, True, trusted=True)
        ep = run_program("epl", t["epl"], py.stdout, True, trusted=True)
        if py.status != "pass":
            print(f"FAIL  {t['id']}: python reference {py.status}\n{py.stderr}")
            bad += 1
        elif ep.status != "pass":
            print(f"FAIL  {t['id']}: epl reference {ep.status}")
            print(f"--- expected (python)\n{py.stdout}--- epl stdout\n{ep.stdout}"
                  f"--- epl stderr\n{ep.stderr}")
            bad += 1
        elif not args.quiet:
            print(f"PASS  {t['id']}")
    print(f"\n───────────────────────────────────────\n"
          f"eval tasks: {len(tasks) - bad} agree   {bad} disagree")
    sys.exit(1 if bad else 0)

def make_client():
    try:
        import anthropic
    except ImportError:
        sys.exit("error: the anthropic package is not installed — "
                 "pip install -r eval/requirements.txt")
    return anthropic, anthropic.Anthropic(max_retries=6)

def extract_code(text, lang):
    fence = LANGS[lang]["fence"]
    blocks = re.findall(r"```" + fence + r"[^\n]*\n(.*?)```", text, re.S | re.I)
    if not blocks:
        blocks = re.findall(r"```[^\n]*\n(.*?)```", text, re.S)
    return blocks[-1] if blocks else None

@dataclass
class Attempt:
    code: str | None
    status: str
    exit_code: int
    stdout: str
    stderr: str
    input_tokens: int
    cache_write_tokens: int
    cache_read_tokens: int
    output_tokens: int

@dataclass
class TaskResult:
    task: str
    lang: str
    passed_first: bool
    passed: bool
    attempts: list = field(default_factory=list)
    error: str | None = None

class ModelError(Exception):
    pass

class AnthropicBackend:
    """Claude through the Anthropic SDK."""

    def __init__(self, args):
        self.anthropic, self.client = make_client()
        self.args = args

    def system(self, lang):
        return [{"type": "text", "text": system_prompt(lang),
                 "cache_control": {"type": "ephemeral"}}]

    def chat(self, system, messages):
        """→ (text, tokens dict, refused?, assistant turn to append)."""
        a = self.anthropic
        try:
            resp = self.client.messages.create(
                model=self.args.model,
                max_tokens=16000,
                system=system,
                thinking={"type": "adaptive"},
                output_config={"effort": self.args.effort},
                messages=messages,
            )
        except a.BadRequestError as e:
            raise ModelError(f"bad request: {e.message}")
        except (a.AuthenticationError, a.PermissionDeniedError) as e:
            raise ModelError(f"auth: {e.message}")
        except a.RateLimitError as e:
            raise ModelError(f"rate limited after retries: {e.message}")
        except a.APIStatusError as e:
            raise ModelError(f"API error {e.status_code}: {e.message}")
        except a.APIConnectionError as e:
            raise ModelError(f"connection error: {e}")
        u = resp.usage
        tokens = dict(input_tokens=u.input_tokens,
                      cache_write_tokens=u.cache_creation_input_tokens or 0,
                      cache_read_tokens=u.cache_read_input_tokens or 0,
                      output_tokens=u.output_tokens)
        text = "".join(b.text for b in resp.content if b.type == "text")
        return text, tokens, resp.stop_reason == "refusal", \
            {"role": "assistant", "content": resp.content}

class OllamaBackend:
    """A local model through Ollama's HTTP API: nothing leaves the machine.
    This is the setting EPL is built for, a small model on the operator's
    own computer."""

    def __init__(self, args):
        self.args = args
        self.url = args.ollama_url.rstrip("/") + "/api/chat"

    def system(self, lang):
        return system_prompt(lang)

    def chat(self, system, messages):
        import urllib.request, urllib.error
        body = {
            "model": self.args.model,
            "messages": [{"role": "system", "content": system}] + messages,
            "stream": False,
            "options": {"temperature": 0, "num_ctx": self.args.num_ctx,
                        "num_predict": self.args.max_output},
        }
        if self.args.think is not None:
            body["think"] = self.args.think == "on"
        req = urllib.request.Request(self.url, data=json.dumps(body).encode(),
                                     headers={"Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=900) as r:
                d = json.loads(r.read())
        except urllib.error.HTTPError as e:
            raise ModelError(f"ollama HTTP {e.code}: {e.read().decode(errors='replace')[:300]}")
        except (urllib.error.URLError, TimeoutError) as e:
            raise ModelError(f"ollama connection error: {e}")
        text = d.get("message", {}).get("content", "")
        text = re.sub(r"<think>.*?</think>", "", text, flags=re.S)
        tokens = dict(input_tokens=d.get("prompt_eval_count", 0), cache_write_tokens=0,
                      cache_read_tokens=0, output_tokens=d.get("eval_count", 0))
        return text, tokens, False, {"role": "assistant", "content": text}

def solve(backend, args, task, lang, expected):
    system = backend.system(lang)
    messages = [{"role": "user", "content": task["prompt"]}]
    result = TaskResult(task["id"], lang, False, False)

    for n in range(args.repairs + 1):
        try:
            text, tokens, refused, turn = backend.chat(system, messages)
        except ModelError as e:
            result.error = str(e)
            return result

        if refused:
            result.attempts.append(Attempt(None, "refused", 0, "", "", **tokens))
            return result

        code = extract_code(text, lang)
        if code is None:
            run = RunResult("no_code", 0, "", "")
        else:
            run = run_program(lang, code, expected, args.no_sandbox)
        result.attempts.append(Attempt(code, run.status, run.exit_code,
                                       run.stdout, run.stderr, **tokens))

        if run.status == "pass":
            result.passed = True
            result.passed_first = (n == 0)
            return result

        messages.append(turn)
        if code is None:
            feedback = (f"Your reply did not contain a ```{LANGS[lang]['fence']} "
                        "code block. Reply with the complete program in one.")
        else:
            feedback = (
                "Running your program produced this:\n\n"
                f"exit status: {run.exit_code if run.status != 'timeout' else 'timed out'}\n"
                f"stdout:\n```\n{run.stdout[-3000:]}\n```\n"
                f"stderr:\n```\n{run.stderr[-3000:]}\n```\n\n"
                "That is not the requested output. Reply with the corrected "
                f"complete program in a single ```{LANGS[lang]['fence']} code block.")
        messages.append({"role": "user", "content": feedback})
    return result

def cost_of(model, rows):
    if model not in PRICES:
        return None
    pin, pout = PRICES[model]
    total = 0.0
    for r in rows:
        for a in r.attempts:
            total += (a.input_tokens * pin + a.cache_write_tokens * pin * 1.25
                      + a.cache_read_tokens * pin * 0.1 + a.output_tokens * pout) / 1e6
    return total

def write_summary(path, args, tasks, rows):
    by_lang = {lang: [r for r in rows if r.lang == lang] for lang in args.langs}
    lines = [f"# EPL eval — {args.model}", "",
             f"- date: {datetime.now(timezone.utc).strftime('%Y-%m-%d %H:%M UTC')}",
             f"- tasks: {len(tasks)}",
             (f"- effort: {args.effort}" if args.provider == "anthropic" else
              f"- provider: ollama (local), temperature 0, context {args.num_ctx} tokens"),
             f"- repairs allowed: {args.repairs}",
             f"- EPL spec: {SPEC_PATH.name} ({len(SPEC_PATH.read_text())} characters)", ""]

    lines += ["| | " + " | ".join(LANGS[l]["name"] for l in args.langs) + " |",
              "|---|" + "---|" * len(args.langs)]

    def row(label, fn):
        lines.append(f"| {label} | " + " | ".join(fn(by_lang[l]) for l in args.langs) + " |")

    def pct(n, d):
        return f"{n}/{d} ({100 * n / d:.0f}%)" if d else "–"

    row("passed first try", lambda rs: pct(sum(r.passed_first for r in rs), len(rs)))
    if args.repairs:
        row(f"passed within {args.repairs} repair(s)",
            lambda rs: pct(sum(r.passed for r in rs), len(rs)))
    for status in ("wrong_output", "syntax_error", "runtime_error", "timeout",
                   "crash", "no_code", "refused"):
        def count(rs, s=status):
            return str(sum(1 for r in rs if r.attempts and r.attempts[0].status == s))
        if any(count(by_lang[l]) != "0" for l in args.langs):
            row(f"first try: {status.replace('_', ' ')}", count)
    row("API errors", lambda rs: str(sum(1 for r in rs if r.error)))
    row("output tokens, first try (mean)", lambda rs: (
        f"{sum(r.attempts[0].output_tokens for r in rs if r.attempts) / max(1, sum(1 for r in rs if r.attempts)):.0f}"))
    for l in args.langs:
        c = cost_of(args.model, by_lang[l])
        if c is not None:
            lines.append(f"\n{LANGS[l]['name']} cost: ${c:.2f}")

    lines += ["", "## Per task", "",
              "| task | " + " | ".join(LANGS[l]["name"] for l in args.langs) + " |",
              "|---|" + "---|" * len(args.langs)]
    index = {(r.task, r.lang): r for r in rows}

    def cell(r):
        if r is None:
            return "–"
        if r.error:
            return "API error"
        if r.passed_first:
            return "pass"
        if r.passed:
            return f"pass after {len(r.attempts) - 1} repair(s)"
        return r.attempts[-1].status.replace("_", " ") if r.attempts else "–"

    for t in tasks:
        lines.append(f"| {t['id']} | " + " | ".join(cell(index.get((t["id"], l)))
                                                    for l in args.langs) + " |")
    path.write_text("\n".join(lines) + "\n")
    return "\n".join(lines)

def cmd_run(args):
    tasks = load_tasks(args.tasks)
    args.langs = args.langs.split(",")
    for l in args.langs:
        if l not in LANGS:
            sys.exit(f"unknown language: {l}")
    sandbox_prefix(Path("/"), args.no_sandbox)

    jobs = len(tasks) * len(args.langs)
    if args.provider == "anthropic" and args.model in PRICES and not args.yes:
        pin, pout = PRICES[args.model]
        spec_tokens = len(SPEC_PATH.read_text()) / 3.5
        guess = jobs * ((spec_tokens * 0.2 + 300) * pin + 3000 * pout) / 1e6
        print(f"{jobs} model conversations on {args.model} (up to {args.repairs} "
              f"repair turns each). Rough cost: ${guess:.2f}–${guess * 2:.2f}.")
        if input("Continue? [y/N] ").strip().lower() != "y":
            sys.exit("aborted")

    print("computing expected outputs from the Python references…")
    expected = {}
    for t in tasks:
        r = run_program("python", t["python"], None, True, trusted=True)
        if r.status != "pass":
            sys.exit(f"reference for {t['id']} failed — run `eval/run.py validate`")
        expected[t["id"]] = r.stdout

    backend = AnthropicBackend(args) if args.provider == "anthropic" else OllamaBackend(args)
    stamp = datetime.now(timezone.utc).strftime("%Y%m%d-%H%M%S")
    safe_model = re.sub(r"[^A-Za-z0-9._-]+", "_", args.model)
    out = EVAL / "results" / f"{stamp}-{safe_model}"
    (out / "programs").mkdir(parents=True)

    work = [(t, l) for l in args.langs for t in tasks]
    done = 0
    import threading
    lock = threading.Lock()

    def save(r):
        """Write each finished conversation at once, so a stopped run keeps
        everything it has done."""
        with lock, open(out / "results.jsonl", "a") as f:
            f.write(json.dumps(asdict(r)) + "\n")
            for i, a in enumerate(r.attempts):
                if a.code is not None:
                    (out / "programs" / f"{r.task}.{r.lang}.{i}{LANGS[r.lang]['suffix']}").write_text(a.code)

    def one(item):
        nonlocal done
        t, l = item
        r = solve(backend, args, t, l, expected[t["id"]])
        save(r)
        done += 1
        mark = "pass" if r.passed_first else ("repaired" if r.passed else
                                              (r.error or r.attempts[-1].status))
        print(f"[{done}/{len(work)}] {t['id']:<22} {l:<7} {mark}", flush=True)
        return r

    started = time.time()
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        rows = list(pool.map(one, work))

    print("\n" + write_summary(out / "summary.md", args, tasks, rows))
    print(f"\n{time.time() - started:.0f}s — results in {out}/")

def cmd_tokens(args):
    tasks = load_tasks(args.tasks)
    anthropic, client = make_client()

    def count(text):
        r = client.messages.count_tokens(model=args.model,
                                         messages=[{"role": "user", "content": text}])
        return r.input_tokens

    base = count("x") - 1
    totals = {"epl": 0, "python": 0}
    print(f"{'task':<22} {'EPL':>6} {'Python':>7}")
    for t in tasks:
        e = count(t["epl"].strip()) - base
        p = count(t["python"].strip()) - base
        totals["epl"] += e
        totals["python"] += p
        print(f"{t['id']:<22} {e:>6} {p:>7}")
    spec = count(SPEC.read_text()) - base
    print(f"{'total':<22} {totals['epl']:>6} {totals['python']:>7}")
    print(f"\nEPL / Python token ratio: {totals['epl'] / totals['python']:.2f}")
    print(f"llms.txt (EPL's spec, sent with every EPL request): {spec} tokens")

def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)

    v = sub.add_parser("validate", help="check the reference solutions agree")
    v.add_argument("--tasks")
    v.add_argument("--quiet", action="store_true")

    r = sub.add_parser("run", help="run the eval against a model")
    r.add_argument("--provider", default="anthropic", choices=["anthropic", "ollama"],
                   help="anthropic (Claude API) or ollama (a local model)")
    r.add_argument("--model", default=None,
                   help="model id (default: claude-opus-5-5, or required with --provider ollama)")
    r.add_argument("--ollama-url", default="http://localhost:11434")
    r.add_argument("--num-ctx", type=int, default=8192,
                   help="ollama context window; must fit llms.txt plus the task")
    r.add_argument("--max-output", type=int, default=1024,
                   help="ollama output token cap per reply")
    r.add_argument("--think", choices=["on", "off"], default=None,
                   help="ollama: force a thinking model's reasoning on or off")
    r.add_argument("--spec", default=None,
                   help="spec file given to EPL attempts (default: llms.txt)")
    r.add_argument("--effort", default="high",
                   choices=["low", "medium", "high", "xhigh", "max"])
    r.add_argument("--langs", default="epl,python")
    r.add_argument("--tasks", help="comma-separated task ids (default: all)")
    r.add_argument("--repairs", type=int, default=1)
    r.add_argument("--jobs", type=int, default=8)
    r.add_argument("--yes", action="store_true", help="skip the cost prompt")
    r.add_argument("--no-sandbox", action="store_true")

    k = sub.add_parser("tokens", help="token counts of the reference solutions")
    k.add_argument("--model", default="claude-opus-5-5")
    k.add_argument("--tasks")

    args = ap.parse_args()
    if args.cmd == "run":
        global SPEC_PATH
        if args.spec:
            SPEC_PATH = Path(args.spec).resolve()
        if args.model is None:
            if args.provider == "ollama":
                ap.error("--provider ollama needs --model, e.g. --model gemma3:4b")
            args.model = "claude-opus-5-5"
    if not EPL.exists():
        sys.exit(f"error: {EPL} not found — run 'make' in build/ first")
    {"validate": cmd_validate, "run": cmd_run, "tokens": cmd_tokens}[args.cmd](args)

if __name__ == "__main__":
    main()
