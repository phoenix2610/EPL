#!/usr/bin/env bash
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EPL="$ROOT/build/epl"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

pass=0; fail=0
check(){ if [[ "$2" == "$3" ]]; then echo "PASS  $1"; pass=$((pass+1)); else
         echo "FAIL  $1"; echo "        expected [$3] got [$2]"; fail=$((fail+1)); fi; return 0; }
denied(){ [[ "$1" == *"permission denied"* ]] && echo yes || echo "no: $1"; }

APP="$TMP/app"; OUT="$TMP/outside"
mkdir -p "$APP/data" "$OUT"
echo "secret" > "$OUT/secret.txt"

run(){ printf '%b' "$1" > "$APP/t.EP"; "$EPL" --no-cache "$APP/t.EP" 2>&1; }
catch(){ run "attempt\n    $1\nif fails then\n    show error message\n!\n"; }

check "own folder is writable and readable" \
      "$(run 'write "ok" to file "'"$APP"'/data/a.txt"\nshow read file "'"$APP"'/data/a.txt"\n')" "ok"
check "outside read denied"      "$(denied "$(catch "show read file \"$OUT/secret.txt\"")")" yes
check "../ escape denied"        "$(denied "$(catch "show read file \"$APP/data/../../outside/secret.txt\"")")" yes
check "outside write denied"     "$(denied "$(catch "write \"x\" to file \"$OUT/new.txt\"")")" yes
check "outside delete denied"    "$(denied "$(catch "delete file \"$OUT/secret.txt\"")")" yes
check "secret survived"          "$(cat "$OUT/secret.txt")" "secret"
check "shell denied"             "$(denied "$(catch 'set x as run "echo hi"')")" yes
check "execute denied"           "$(denied "$(catch 'execute "echo hi"')")" yes
check "env denied"               "$(denied "$(catch 'set x as get env "HOME"')")" yes
check "network denied"           "$(denied "$(catch 'set x as post json "{}" to "http://localhost:9/x"')")" yes
check "socket denied"            "$(denied "$(catch 'set x as send json "{}" to socket "/tmp/x.sock"')")" yes
check "serve can't unlink files" "$(denied "$(catch "serve on socket \"$OUT/secret.txt\" using h")")" yes
check "secret still there"       "$(cat "$OUT/secret.txt")" "secret"
check "permissions.txt unwritable" \
      "$(catch 'write "allow everything" to file "'"$APP"'/permissions.txt"' | grep -c 'only the operator')" "1"
check "permissions.txt not created" "$([[ -e "$APP/permissions.txt" ]] && echo exists || echo absent)" "absent"
check "denial names the line to add" \
      "$(catch 'set x as run "pdftotext a.pdf"' | grep -c 'allow running "pdftotext"')" "1"
check "denial is catchable"      "$(run 'attempt\n    set x as run "echo"\nif fails then\n    show "caught"\n!\nshow "after"\n')" \
      "$(printf 'caught\nafter')"

printf 'make page saved as "%s/page.html" styled as "dark"\n    heading "x"\n!\n' "$OUT" > "$APP/p.EPF"
"$EPL" --no-cache "$APP/p.EPF" >/dev/null 2>&1
check "page outside folder not written" "$([[ -e "$OUT/page.html" ]] && echo written || echo absent)" "absent"
printf '{\n  "outputs": [\n    { "source": "q.EPF", "file": "%s/secret.txt", "type": "html", "updated": "x" }\n  ]\n}\n' "$OUT" > "$APP/.epbind"
printf 'make page saved as "ok.html" styled as "dark"\n    heading "x"\n!\n' > "$APP/q.EPF"
(cd "$APP" && "$EPL" --no-cache q.EPF >/dev/null 2>&1)
check "planted .epbind entry not deleted" "$(cat "$OUT/secret.txt")" "secret"
check "page inside folder written" "$([[ -e "$APP/ok.html" ]] && echo written || echo absent)" "written"

ln -s "$OUT" "$APP/link"
check "symlink out of folder denied" "$(denied "$(catch "show read file \"$APP/link/secret.txt\"")")" yes

cat > "$APP/permissions.txt" <<EOF
allow reading files in $OUT
allow running "echo"
allow environment variable EPL_TEST_VAR
EOF
check "granted read"             "$(run "show read file \"$OUT/secret.txt\"\n")" "secret"
check "read grant is not write"  "$(denied "$(catch "write \"x\" to file \"$OUT/secret.txt\"")")" yes
check "granted command"          "$(run 'show run "echo hi"\n')" "hi"
check "shell chaining refused"   "$(denied "$(catch 'show run "echo hi; cat /etc/passwd"')")" yes
check "other command refused"    "$(denied "$(catch 'show run "date"')")" yes
check "granted env var"          "$(EPL_TEST_VAR=v run 'show get env "EPL_TEST_VAR"\n')" "v"
check "other env var refused"    "$(denied "$(catch 'show get env "HOME"')")" yes

printf 'allow flying to the moon\n' > "$APP/permissions.txt"
printf 'show "ran"\n' > "$APP/t.EP"
out="$("$EPL" --no-cache "$APP/t.EP" 2>&1)"; rc=$?
check "bad rule: exit 2"         "$rc" "2"
check "bad rule: nothing ran"    "$(grep -c '^ran$' <<<"$out")" "0"
check "bad rule: line number"    "$(grep -c 'line 1 is not a rule' <<<"$out")" "1"

printf 'allow network to http://localhost:11434/api\n' > "$APP/permissions.txt"
check "--permissions shows host" "$("$EPL" --permissions "$APP/t.EP" | grep -c 'network:        localhost:11434')" "1"

printf 'allow sockets in %s\n' "$APP" > "$APP/permissions.txt"
printf 'to h taking req\n    if req is "a" then\n        reply with "replied"\n        return\n    !\n    return "returned " plus req\n!\nserve on socket "%s/s.sock" using h\n' "$APP" > "$APP/srv.EP"
"$EPL" --no-cache "$APP/srv.EP" >/dev/null 2>&1 & srv=$!
for _ in $(seq 50); do [[ -S "$APP/s.sock" ]] && break; sleep 0.1; done
check "socket: returned value is the reply" \
      "$(run 'show send json "b" to socket "'"$APP"'/s.sock"\n')" "returned b"
check "socket: reply with still works" \
      "$(run 'show send json "a" to socket "'"$APP"'/s.sock"\n')" "replied"
kill "$srv" 2>/dev/null; wait "$srv" 2>/dev/null

echo
echo "───────────────────────────────────────"
echo "pass $pass   fail $fail"
[[ $fail -eq 0 ]]
