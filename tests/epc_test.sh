#!/usr/bin/env bash
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EPL="$ROOT/build/epl"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

pass=0; fail=0
ok()   { echo "PASS  $1"; pass=$((pass+1)); return 0; }
bad()  { echo "FAIL  $1"; echo "        $2"; fail=$((fail+1)); return 0; }
check(){ [[ "$2" == "$3" ]] && ok "$1" || bad "$1" "expected [$3] got [$2]"; }

SRC="$TMP/prog.EP"
EPC="$TMP/prog.EPC"

printf 'set greeting as "one"\nshow greeting\n' > "$SRC"
out1="$("$EPL" "$SRC" 2>/dev/null)"
check "creates .EPC on first run" "$([[ -f $EPC ]] && echo yes || echo no)" "yes"
check "cold output correct" "$out1" "one"

out2="$("$EPL" "$SRC" 2>/dev/null)"
check "hot output identical" "$out2" "one"
status="$("$EPL" --cache-status "$SRC" 2>&1 >/dev/null | grep -c 'loaded from .EPC')"
check "second run reports a cache hit" "$status" "1"

sleep 1.1                      # ensure a distinct mtime
printf 'set greeting as "two"\nshow greeting\n' > "$SRC"
out3="$("$EPL" "$SRC" 2>/dev/null)"
check "edited source is re-parsed, not served stale" "$out3" "two"

printf 'set greeting as "three"\nshow greeting\n' > "$SRC"
"$EPL" "$SRC" >/dev/null 2>&1
printf 'garbage-not-an-epc-file' > "$EPC"
out4="$("$EPL" "$SRC" 2>/dev/null)"
check "corrupt cache falls back to source" "$out4" "three"

"$EPL" "$SRC" >/dev/null 2>&1
head -c 20 "$EPC" > "$EPC.part" && mv "$EPC.part" "$EPC"
out5="$("$EPL" "$SRC" 2>/dev/null)"
check "truncated cache falls back to source" "$out5" "three"

"$EPL" "$SRC" >/dev/null 2>&1
printf 'EPLC\xff\xff\xff\xff' | dd of="$EPC" bs=1 seek=0 conv=notrunc status=none
out6="$("$EPL" "$SRC" 2>/dev/null)"
check "wrong format/layout stamp falls back" "$out6" "three"

rm -f "$EPC"
out7="$("$EPL" --no-cache "$SRC" 2>/dev/null)"
check "--no-cache output correct" "$out7" "three"
check "--no-cache writes no .EPC" "$([[ -f $EPC ]] && echo yes || echo no)" "no"

out8="$(EPL_NO_CACHE=1 "$EPL" "$SRC" 2>/dev/null)"
check "EPL_NO_CACHE output correct" "$out8" "three"
check "EPL_NO_CACHE writes no .EPC" "$([[ -f $EPC ]] && echo yes || echo no)" "no"

RO="$TMP/ro"; mkdir -p "$RO"
printf 'show "readonly ok"\n' > "$RO/r.EP"
chmod a-w "$RO"
out9="$("$EPL" "$RO/r.EP" 2>/dev/null)"
chmod u+w "$RO"
check "unwritable dir still runs" "$out9" "readonly ok"

cat > "$TMP/wide.EP" <<'EOF'
set scores as [85, 92, 78]
set passed as scores where score at least 80
show passed
show total of scores
if 5 at least 3 then
    show "yes"
otherwise
    show "no"
!
for each s in scores
    show s
!
repeat 2 times with i
    show "i=" plus i
!
to twice taking n, return n times 2!
set d by twice with 21
show d
set doc as parse json "{\"a\":{\"b\":7}}"
show field "a.b" from doc
attempt
    fail with "boom"
if fails then
    show "caught " plus error message
!
EOF
cold="$(EPL_NO_CACHE=1 "$EPL" "$TMP/wide.EP" 2>/dev/null)"
"$EPL" "$TMP/wide.EP" >/dev/null 2>&1
hot="$("$EPL" "$TMP/wide.EP" 2>/dev/null)"
check "wide AST round-trips identically" "$hot" "$cold"

echo
echo "───────────────────────────────────────"
echo "pass $pass   fail $fail"
(( fail > 0 )) && exit 1
exit 0
