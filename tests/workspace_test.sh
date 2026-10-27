#!/usr/bin/env bash
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EPL="$ROOT/build/epl"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

pass=0; fail=0
ok()  { echo "PASS  $1"; pass=$((pass+1)); return 0; }
bad() { echo "FAIL  $1"; echo "        $2"; fail=$((fail+1)); return 0; }
has() { grep -qF "$2" "$1" && ok "$3" || bad "$3" "missing: $2"; }
hasnt(){ grep -qF "$2" "$1" && bad "$3" "unexpected: $2" || ok "$3"; }

mkdir -p "$TMP/catalog" "$TMP/billing"

cat > "$TMP/catalog/books.EP" <<'EOF'
describe books as "Book catalogue"
describe count_available as "Counts available books"
to count_available taking flags
    return total of flags
!
EOF

cat > "$TMP/billing/fines.EP" <<'EOF'
import "../catalog/books.EP"
describe fines as "Fines, depends on catalogue"
describe receivables as "Total receivable"
to receivables taking flags, fines
    set avail by count_available with flags
    return total of fines
!
EOF

cat > "$TMP/main.EP" <<'EOF'
describe main as "Entry point"
set r by receivables with 1 and 2
set x by undefined_helper with r
show r
EOF

P="$TMP/PROJECT.EPD"
"$EPL" --index "$TMP" >/dev/null 2>&1

has  "$P" "EPD-WORKSPACE 1.0" "workspace header present"
has  "$P" "▸ billing/fines.EP" "module listed with relative path"
has  "$P" "count_available" "activity name in map"
has  "$P" "taking flags, fines" "declared parameters listed"

has  "$P" "CALL GRAPH" "call graph section present"
has  "$P" "billing/fines.EP             →  catalog/books.EP" "declared import edge detected"
has  "$P" "catalog/books.EP:count_available" "reverse-caller entry present"
has  "$P" "← billing/fines.EP: receivables" "caller attributed to enclosing activity"
has  "$P" "undefined_helper" "unresolved call flagged"

cat > "$TMP/rec.EP" <<'EOF'
describe rec as "recursion module"
to walk taking n
    set s by walk with n
    return n
!
EOF
"$EPL" --index "$TMP" >/dev/null 2>&1
grep -A50 "unresolved calls" "$P" 2>/dev/null | grep -qF ":walk  →  walk" \
    && bad "recursion not flagged unresolved" "walk shown as unresolved" \
    || ok "recursion resolves intra-module (not unresolved)"

has "$P" "module imports (declared)" "declared-imports section present"
has "$P" "billing/fines.EP" "importer listed in import edges"
grep -A40 "missing imports" "$P" 2>/dev/null | grep -qF "main.EP:receivables" \
    || grep -A40 "missing imports" "$P" 2>/dev/null | grep -qF "receivables" \
    && ok "missing-import diagnostic emitted for unimported callee" \
    || bad "missing-import diagnostic" "expected receivables flagged"
has "$P" "import \"billing/fines.EP\"" "missing-import suggests the fix"

mkdir -p "$TMP/legit/lib"
cat > "$TMP/legit/lib/u.EP" <<'EOF'
to helper
    return 1
!
EOF
cat > "$TMP/legit/app.EP" <<'EOF'
import "lib/u.EP"
to go
    set h by helper
    return h
!
EOF
"$EPL" --index "$TMP/legit" >/dev/null 2>&1
LP="$TMP/legit/PROJECT.EPD"
grep -q "MISSING-IMPORT" "$LP" && grep -A30 "MISSING-IMPORT" "$LP" | grep -q "helper" \
    && bad "legit imported call not flagged" "helper wrongly flagged missing" \
    || ok "legitimate imported call not flagged missing"

mkdir -p "$TMP/trans"
cat > "$TMP/trans/base.EP" <<'EOF'
to base_fn
    return 1
!
EOF
cat > "$TMP/trans/mid.EP" <<'EOF'
import "base.EP"
to mid_fn
    set b by base_fn
    return b
!
EOF
cat > "$TMP/trans/top.EP" <<'EOF'
import "mid.EP"
to top_fn
    set b by base_fn
    return b
!
EOF
"$EPL" --index "$TMP/trans" >/dev/null 2>&1
TP="$TMP/trans/PROJECT.EPD"
if grep "CALL GRAPH" "$TP" | grep -q "0 MISSING-IMPORT"; then
    ok "transitive import counts as reachable (top→mid→base)"
else
    bad "transitive import reachable" "top→mid→base should resolve base_fn"
fi

"$EPL" --index "$TMP" >/dev/null 2>&1; a="$(grep -v generated "$P")"
"$EPL" --index "$TMP" >/dev/null 2>&1; b="$(grep -v generated "$P")"
[[ "$a" == "$b" ]] && ok "index is byte-stable across runs" \
                   || bad "index nondeterministic" "two runs differ"

mkdir -p "$TMP/empty"
"$EPL" --index "$TMP/empty" >/dev/null 2>&1
rc=$?
[[ $rc -ne 0 && ! -f "$TMP/empty/PROJECT.EPD" ]] \
    && ok "empty dir: no index, nonzero exit" \
    || bad "empty dir handling" "expected failure + no file"

echo
echo "───────────────────────────────────────"
echo "pass $pass   fail $fail"
(( fail > 0 )) && exit 1
exit 0
