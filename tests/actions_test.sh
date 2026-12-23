#!/usr/bin/env bash
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EPL="$ROOT/build/epl"
TMP="$(mktemp -d)"
SRV=""
trap '[[ -n "$SRV" ]] && kill "$SRV" 2>/dev/null; rm -rf "$TMP"' EXIT

pass=0; fail=0
check(){ if [[ "$2" == "$3" ]]; then echo "PASS  $1"; pass=$((pass+1)); else
         echo "FAIL  $1"; echo "        expected [$3] got [$2]"; fail=$((fail+1)); fi; return 0; }
has(){ [[ "$1" == *"$2"* ]] && echo yes || echo "no: $1"; }

cd "$TMP"
cat > shop.EP <<'EOF'
make table "stock"
to sell taking product, qty
    set rows as records in "stock" where name is product
    if rows is empty then
        fail with "no " plus product
    !
    return qty times 2
!
to takings
    return 42
!
to secret
    return "hidden"
!
EOF
PORT=$(( 20000 + $$ % 20000 ))
cat > web.EP <<EOF
import "shop.EP"
serve on port $PORT offering sell, takings
EOF
cat > seed.EP <<'EOF'
make table "stock"
delete from "stock"
save into "stock" with name as "bread"
EOF
cat > page.EPF <<'EOF'
set n as count records in "stock"
make page saved as "page.html" styled as "dark"
    make stat "Rows" from n
    make form "Sell" for sell
        input "product" labeled "Product"
        input "qty" labelled "Quantity"
        then refresh the page
    !
    make button "Takings" for takings then show the reply
!
EOF
"$EPL" seed.EP >/dev/null

check "valid page passes --check" "$("$EPL" --check page.EPF 2>&1; echo $?)" "0"
bad(){ sed "$1" page.EPF > bad.EPF; "$EPL" --check bad.EPF 2>&1; }
check "typo'd activity gets a hint" \
      "$(has "$(bad 's/for sell$/for sel/')" "offers no 'sel' — did you mean 'sell'?")" yes
check "missing input named" \
      "$(has "$(bad '/input "qty"/d')" 'missing input "qty" (sell takes product, qty)')" yes
check "extra input refused" \
      "$(has "$(bad 's/input "product" labeled "Product"/input "product"\n        input "price"/')" 'sell takes product, qty, not "price"')" yes
check "defined but not offered" \
      "$(has "$(bad 's/for takings/for secret/')" "secret exists, but web.EP doesn't offer it")" yes
check "button for an activity with inputs" \
      "$(has "$(bad 's/for takings/for sell/')" 'so use a form with an input for each')" yes
check "bad page exits 1" "$(bad 's/for sell$/for sel/' >/dev/null; echo $?)" "1"
check "bad page writes no html" "$(rm -f page.html; "$EPL" bad.EPF >/dev/null 2>&1; [[ -e page.html ]] && echo written || echo none)" "none"
cp web.EP web2.EP
check "two backends are ambiguous" "$(has "$("$EPL" --check page.EPF 2>&1)" 'more than one program here serves on a port')" yes
rm -f web2.EP web2.EPC
mkdir -p alone && cp page.EPF alone/
check "no backend in the folder" "$(has "$("$EPL" --check alone/page.EPF 2>&1)" 'no backend in this folder serves pages')" yes
printf 'import "shop.EP"\nserve on port 9 offering sel\n' > typo.EP
check "server offering a typo" "$(has "$("$EPL" --check typo.EP 2>&1)" "cannot offer 'sel': no activity has that name — did you mean 'sell'?")" yes
rm -f typo.EP typo.EPC

"$EPL" page.EPF >/dev/null
check "form names the activity" "$(grep -c 'data-epl-act="sell" data-epl-after="refresh"' page.html)" "1"
check "inputs named after parameters" "$(grep -c 'name="qty"' page.html)" "1"
check "action script in its own tag" "$(grep -c "fetch('/epl/'" page.html)" "1"

check "serving needs the operator's line" \
      "$(has "$("$EPL" web.EP 2>&1)" "allow serving on port $PORT")" yes
echo "allow serving on port $PORT" > permissions.txt
"$EPL" web.EP > server.log 2>&1 & SRV=$!
for _ in $(seq 50); do curl -s -o /dev/null "localhost:$PORT/" && break; sleep 0.1; done
post(){ curl -s -X POST -H 'Content-Type: application/json' "${@:2}" "localhost:$PORT/epl/$1"; }
check "action replies"             "$(post sell -d '{"product":"bread","qty":3}')" '{"ok":true,"reply":6}'
check "a failing activity's error" "$(post sell -d '{"product":"cake","qty":1}')" '{"ok":false,"error":"no cake"}'
check "missing input refused"      "$(post sell -d '{"product":"bread"}')" \
      '{"ok":false,"error":"sell needs '"'"'qty'"'"' (it takes product, qty)"}'
check "extra input refused"        "$(has "$(post sell -d '{"product":"bread","qty":1,"x":1}')" "does not take 'x'")" yes
check "unoffered activity refused" "$(has "$(post secret -d '{}')" "'secret' is not offered")" yes
check "no-input activity"          "$(post takings)" '{"ok":true,"reply":42}'
check "non-JSON request refused"   "$(has "$(curl -s -X POST -d '{}' "localhost:$PORT/epl/takings")" 'send the inputs as JSON')" yes
check "other sites refused"        "$(has "$(post takings -H 'Origin: http://evil.example')" 'other sites are refused')" yes
code(){ curl -s -o /dev/null -w '%{http_code}' "localhost:$PORT/$1"; }
check "page is served"             "$(code page.html)" "200"
check "sources are not served"     "$(code shop.EP)" "404"
check "permissions are not served" "$(code permissions.txt)" "404"
check "data is not served"         "$(code .epdata/stock.jsonl)" "404"
check "no climbing out"            "$(code '%2e%2e/etc/passwd')" "404"
"$EPL" seed.EP >/dev/null; printf 'make table "stock"\nsave into "stock" with name as "bun"\n' > more.EP; "$EPL" more.EP >/dev/null
check "page rebuilt with live data on request" \
      "$(curl -s "localhost:$PORT/page.html" | grep -o 'epl-stat-value">[0-9]*' | cut -d'>' -f2)" "2"
kill "$SRV" 2>/dev/null; wait "$SRV" 2>/dev/null; SRV=""
check "server log names each action" "$(grep -c '\[EPL\] sell → ' server.log)" "2"

echo
echo "───────────────────────────────────────"
echo "pass $pass   fail $fail"
[[ $fail -eq 0 ]]
