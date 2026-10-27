#!/usr/bin/env bash
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EPL="$ROOT/build/epl"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

pass=0; fail=0
check(){ if [[ "$2" == "$3" ]]; then echo "PASS  $1"; pass=$((pass+1)); else
         echo "FAIL  $1"; echo "        expected [$3] got [$2]"; fail=$((fail+1)); fi; return 0; }
run(){ ( cd "$TMP" && "$EPL" "$1" 2>/dev/null ); }

cat > "$TMP/seed.EP" <<'EOF'
make table "users"
save into "users" with name as "alice", age as 30, tier as "gold"
save into "users" with name as "bob", age as 17, tier as "silver"
save into "users" with name as "carol", age as 25, tier as "gold"
EOF
run "$TMP/seed.EP" >/dev/null

cat > "$TMP/count.EP" <<'EOF'
show count records in "users"
EOF
check "rows persist across runs" "$(run "$TMP/count.EP")" "3"

check "store is JSONL (3 lines)" "$(wc -l < "$TMP/.epdata/users.jsonl" | tr -d ' ')" "3"
check "first row is a JSON object" \
    "$(head -1 "$TMP/.epdata/users.jsonl")" '{"name":"alice","age":30,"tier":"gold"}'

cat > "$TMP/all.EP" <<'EOF'
show size of records in "users"
EOF
check "query all returns every row" "$(run "$TMP/all.EP")" "3"

cat > "$TMP/adults.EP" <<'EOF'
show count records in "users" where age at least 18
EOF
check "numeric column filter (count where)" "$(run "$TMP/adults.EP")" "2"

cat > "$TMP/adults2.EP" <<'EOF'
set adults as records in "users" where age at least 18
show size of adults
EOF
check "numeric column filter (list + size of)" "$(run "$TMP/adults2.EP")" "2"

cat > "$TMP/gold.EP" <<'EOF'
show count records in "users" where tier is "gold"
EOF
check "string column filter" "$(run "$TMP/gold.EP")" "2"

cat > "$TMP/names.EP" <<'EOF'
for each u in records in "users" where tier is "gold"
    show field "name" from u
!
EOF
check "field access on records" "$(run "$TMP/names.EP")" "$(printf 'alice\ncarol')"

cat > "$TMP/delminors.EP" <<'EOF'
delete from "users" where age less than 18
EOF
run "$TMP/delminors.EP" >/dev/null
check "delete where removes matching rows" "$(run "$TMP/count.EP")" "2"
check "delete is durable on disk" "$(wc -l < "$TMP/.epdata/users.jsonl" | tr -d ' ')" "2"

cat > "$TMP/ghost.EP" <<'EOF'
show count records in "ghosts"
show size of records in "ghosts"
EOF
check "missing table queries empty" "$(run "$TMP/ghost.EP")" "$(printf '0\n0')"

cat > "$TMP/clear.EP" <<'EOF'
delete from "users"
show count records in "users"
EOF
check "delete all clears table" "$(run "$TMP/clear.EP")" "0"

cat > "$TMP/esc.EP" <<'EOF'
make table "notes"
save into "notes" with title as "a, \"b\", c"
for each nn in records in "notes"
    show field "title" from nn
!
EOF
check "comma/quote values round-trip" "$(run "$TMP/esc.EP")" 'a, "b", c'

cat > "$TMP/ident.EP" <<'EOF'
set records as 5
set save as 3
set table as 2
show records plus save plus table
EOF
check "db words free as identifiers" "$(run "$TMP/ident.EP")" "10"

cat > "$TMP/cache.EP" <<'EOF'
make table "c"
save into "c" with v as 1
show count records in "c"
EOF
rm -f "$TMP/.epdata/c.jsonl" "$TMP"/*.EPC
cold="$( cd "$TMP" && EPL_NO_CACHE=1 "$EPL" "$TMP/cache.EP" 2>/dev/null )"
rm -f "$TMP/.epdata/c.jsonl"
( cd "$TMP" && "$EPL" "$TMP/cache.EP" >/dev/null 2>&1 )     # warm the cache
rm -f "$TMP/.epdata/c.jsonl"
hot="$( cd "$TMP" && "$EPL" "$TMP/cache.EP" 2>/dev/null )"
check "DB output identical cold vs cached" "$hot" "$cold"

cat > "$TMP/upd.EP" <<'EOF'
make table "stock"
delete from "stock"
save into "stock" with name as "bread", qty as 20
save into "stock" with name as "bun", qty as 8
set warm as records in "stock" where name is "bun"
delete from "stock" where name is "bread"
save into "stock" with name as "bread", qty as 15
show count records in "stock" where name is "bun"
show count records in "stock" where name is "bread"
delete from "stock" where name is "bun"
save into "stock" with name as "bun", qty as 123456
show count records in "stock" where name is "bread"
show count records in "stock" where name is "bun"
EOF
check "index fresh after delete + re-save" "$(run "$TMP/upd.EP" | tr '\n' ' ')" "1 1 1 1 "

echo
echo "───────────────────────────────────────"
echo "pass $pass   fail $fail"
(( fail > 0 )) && exit 1
exit 0
