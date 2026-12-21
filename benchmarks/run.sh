#!/usr/bin/env bash
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EPL="$ROOT/build/epl"
W="$ROOT/benchmarks/workloads"
B="$ROOT/benchmarks/bench.py"

[[ -x "$EPL" ]] || { echo "build epl first: (cd build && make)" >&2; exit 2; }

: > "$W/empty.EP"; : > "$W/empty.py"

echo "=== correctness: output must be identical ==="
if diff <("$EPL" "$W/test.EP" 2>/dev/null) <(python3 "$W/test.py"); then
    echo "  identical"
else
    echo "  MISMATCH" >&2; exit 1
fi

run() {
    echo
    echo "=== $1 ==="
    python3 "$B" "$ROOT/build" "EPL" "$EPL $2" "Python" "python3 $3"
}

run "startup only (empty file)"          "$W/empty.EP"      "$W/empty.py"
run "test.EP as written"                 "$W/test.EP"       "$W/test.py"
run "arithmetic loop, 400k iterations"   "$W/loop_400000.EP" "$W/loop_400000.py"
run "activity/function calls, 50k"       "$W/call.EP"       "$W/call.py"
run "string concat + int->str, 20k"      "$W/str.EP"        "$W/str.py"
run "variable lookup, 200 vars in scope" "$W/env_200.EP"    "$W/env_200.py"
run "front-end: lex+parse 2000 lines"    "$W/many.EP"       "$W/many.py"

echo
echo "See benchmarks/RESULTS.md for the analysis."
