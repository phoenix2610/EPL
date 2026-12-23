#!/usr/bin/env bash
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EPL="$ROOT/build/epl"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
pass=0; fail=0
hint(){ printf '%b' "$2" > "$TMP/t.EP"
        out="$("$EPL" --no-cache "$TMP/t.EP" 2>&1)"     # exits non-zero by design
        if grep -qF -- "$3" <<<"$out"; then echo "PASS  $1"; pass=$((pass+1))
        else echo "FAIL  $1"; head -2 <<<"$out" | sed 's/^/        /'; fail=$((fail+1)); fi; }

hint "print → show"            'print 5\n'                         'write: show VALUE'
hint "def → to"                'def add(a, b):\n'                  'to NAME taking A, B'
hint "let → set"               'let x = 1\n'                       'set NAME as VALUE'
hint "x = 5 → set"             'x = 5\n'                           'set x as VALUE'
hint "elif → otherwise if"     'elif x then\n'                     'otherwise if CONDITION then'
hint "} → !"                   '}\n'                               'blocks end with !'
hint "bare call → set by"      'gcd with 4\n'                      'set RESULT by gcd with ARG'
hint "leftover after statement" 'show 1 of FizzBuzz\n'                   'one statement per line'
hint "python for loop"         'for i in range(3):\n'              'for each ITEM in LIST'
hint "unclosed block"          'if 1 is 1 then\n    show 1\n'      "never closed with '!'"
hint "typo'd name"             'set total as 1\nshow totl\n'       "did you mean 'total'"
hint "sort(x)"                 'set p as [2, 1]\nshow sort p\n'    'write: sorted LIST'
hint "bad index"               'show item 5 of [1, 2]\n'           'numbered 0 to 1'
hint "text arithmetic"         'show "a" times 2\n'                "needs numbers"

echo
echo "───────────────────────────────────────"
echo "pass $pass   fail $fail"
[[ $fail -eq 0 ]]
