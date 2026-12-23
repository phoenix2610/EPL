#!/usr/bin/env python3
"""Check that every example in llms.txt runs and prints what it claims.

llms.txt is the spec a model writes EPL from. A wrong example teaches a model
wrong code, so each ```epl block is executed and, when an ```output block
follows it, stdout must match exactly. Blocks tagged ```epl-noexec (file I/O,
sockets, stdin) are only syntax-checked with `epl --check`.
"""

import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EPL = ROOT / "build" / "epl"
SPECS = [ROOT / "llms.txt", ROOT / "llms-small.txt"]

BLOCK = re.compile(r"```(epl|epl-noexec|output)\n(.*?)```", re.S)

def main():
    passed = failed = 0
    for spec in SPECS:
        p, f = check_spec(spec)
        passed += p
        failed += f
    print(f"\n───────────────────────────────────────\npass {passed}   fail {failed}")
    sys.exit(1 if failed else 0)

def check_spec(spec):
    text = spec.read_text()
    blocks = [(m.group(1), m.group(2), text.count("\n", 0, m.start()) + 1)
              for m in BLOCK.finditer(text)]

    passed = failed = 0
    with tempfile.TemporaryDirectory() as tmp:
        for i, (kind, body, line) in enumerate(blocks):
            if kind == "output":
                continue
            src = Path(tmp) / f"block{i}.EP"
            src.write_text(body)
            args = [str(EPL), "--no-cache"]
            if kind == "epl-noexec":
                args.append("--check")
            r = subprocess.run(args + [str(src)], capture_output=True,
                               text=True, timeout=10, cwd=tmp)

            problem = None
            if r.returncode != 0:
                problem = f"exit {r.returncode}\n{r.stderr.strip()}"
            elif kind == "epl" and i + 1 < len(blocks) and blocks[i + 1][0] == "output":
                want = blocks[i + 1][1]
                if r.stdout != want:
                    problem = f"output differs\n--- expected\n{want}--- got\n{r.stdout}"

            if problem:
                failed += 1
                print(f"FAIL  {spec.name}:{line}  {problem}")
            else:
                passed += 1
                print(f"PASS  {spec.name}:{line}")

    return passed, failed

if __name__ == "__main__":
    main()
