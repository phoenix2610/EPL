#!/usr/bin/env bash
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EPL="$ROOT/build/epl"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

pass=0; fail=0
check(){ if [[ "$2" == "$3" ]]; then echo "PASS  $1"; pass=$((pass+1)); else
         echo "FAIL  $1"; echo "        expected [$3] got [$2]"; fail=$((fail+1)); fi; return 0; }

L="$TMP/lib"; mkdir -p "$L"

cat > "$L/math.EP" <<'EOF'
describe math as "math helpers"
set pi as 3
describe square as "n squared"
to square taking n
    return n times n
!
describe cube as "n cubed"
to cube taking n
    set s by square with n
    return s times n
!
EOF

cat > "$L/t1.EP" <<'EOF'
import "math.EP"
set a by square with 6
show a
EOF
check "imported activity callable" "$("$EPL" "$L/t1.EP" 2>/dev/null)" "36"

cat > "$L/t2.EP" <<'EOF'
import "math.EP"
show pi
EOF
check "imported constant visible" "$("$EPL" "$L/t2.EP" 2>/dev/null)" "3"

cat > "$L/t3.EP" <<'EOF'
import "math.EP"
set c by cube with 4
show c
EOF
check "internal cross-activity call works" "$("$EPL" "$L/t3.EP" 2>/dev/null)" "64"

cat > "$L/noisy.EP" <<'EOF'
show "SIDE_EFFECT"
to ping
    return "pong"
!
EOF
cat > "$L/t4.EP" <<'EOF'
import "noisy.EP"
set p by ping
show p
EOF
check "no side effects on import" "$("$EPL" "$L/t4.EP" 2>/dev/null)" "pong"

cat > "$L/t5.EP" <<'EOF'
attempt
    import "nope.EP"
if fails then
    show "caught"
!
show "alive"
EOF
check "missing import catchable" "$("$EPL" "$L/t5.EP" 2>/dev/null)" "$(printf 'caught\nalive')"

cat > "$L/a.EP" <<'EOF'
import "b.EP"
to from_a
    return "A"
!
EOF
cat > "$L/b.EP" <<'EOF'
import "a.EP"
to from_b
    return "B"
!
EOF
cat > "$L/t6.EP" <<'EOF'
import "a.EP"
show from_a plus from_b
EOF
check "circular imports terminate" "$(timeout 5 "$EPL" "$L/t6.EP" 2>/dev/null)" "AB"

cat > "$L/t7.EP" <<'EOF'
import "math.EP"
import "math.EP"
set a by square with 7
show a
EOF
check "double import dedups" "$("$EPL" "$L/t7.EP" 2>/dev/null)" "49"

mkdir -p "$L/sub"
cat > "$L/sub/base.EP" <<'EOF'
to base_val
    return 100
!
EOF
cat > "$L/mid.EP" <<'EOF'
import "sub/base.EP"
to mid_val
    set b by base_val
    return b plus 1
!
EOF
cat > "$L/t8.EP" <<'EOF'
import "mid.EP"
set m by mid_val
show m
EOF
check "transitive import resolves" "$("$EPL" "$L/t8.EP" 2>/dev/null)" "101"

rm -f "$L"/*.EPC "$L"/sub/*.EPC
cat > "$L/dep.EP" <<'EOF'
to ver
    return "one"
!
EOF
cat > "$L/t9.EP" <<'EOF'
import "dep.EP"
show ver
EOF
"$EPL" "$L/t9.EP" >/dev/null 2>&1      # caches t9 + dep
sleep 1.1
cat > "$L/dep.EP" <<'EOF'
to ver
    return "two"
!
EOF
check "edited dependency picked up under cache" "$("$EPL" "$L/t9.EP" 2>/dev/null)" "two"

rm -f "$L"/*.EPC "$L"/sub/*.EPC
c="$(EPL_NO_CACHE=1 "$EPL" "$L/t3.EP" 2>/dev/null)"
"$EPL" "$L/t3.EP" >/dev/null 2>&1
h="$("$EPL" "$L/t3.EP" 2>/dev/null)"
check "cold output equals hot output" "$h" "$c"

echo
echo "───────────────────────────────────────"
echo "pass $pass   fail $fail"
(( fail > 0 )) && exit 1
exit 0
