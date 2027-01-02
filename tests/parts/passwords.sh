#!/bin/bash
# 056: the whole way of secret-passwords with a fake browser. tests/run.sh runs this file.
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"
PH="$ROOT/build/test/secret-passwords-test"
if [ ! -x "$PH" ]; then
  echo "skip  056: no test build of the Passwords helper (swiftc is needed)"
  finish; exit
fi
export FB_DIR="$TMP/fb" SECRET_PASSWORDS_TEST_BROWSER="$ROOT/tests/fake-browser.pl"
mkdir -p "$FB_DIR" "$TMP/t"
printf '#!/bin/bash\nprintf "%%s\\n" "$*" > "%s/code-args"\nprintf "%%s\\n" "${FB_CODE-123 456}"\n' "$TMP" > "$TMP/code"; chmod +x "$TMP/code"
V='pä"ss 99$x'
VH="$(printf '%s' "$V" | xxd -p | tr -d '\n')"
# ph MODE INPUT [CODE-COMMAND]: the answer in $TMP/out, the exit code in $rc. NSTemporaryDirectory
# does not follow TMPDIR in each case, so the profile folder comes from the arguments of the browser.
ph() { : > "$FB_DIR/calls"; rc=0; printf '%b' "$2" | "$PH" "$1" --extension "$ROOT/helper/passwords/extension" --code-command "${3:-$TMP/code}" --code-arg x > "$TMP/out" 2> "$TMP/err" || rc=$?; }
got() { [ "$rc" = "$1" ] && [ "$(cat "$TMP/out")" = "$(printf '%b' "$2")" ]; }
bad() { fail=$((fail + 1)); echo "FAIL  $1 (exit $rc: $(head -2 "$TMP/err" | tr '\n' ' '))"; }
# the browser is stopped and its folder is deleted
clean() {
  local d; d="$(sed -n 's/^--user-data-dir=//p' "$FB_DIR/argv")"
  [[ "$d" == */secret-passwords.*/profile ]] && [ ! -e "${d%/profile}" ] && ! kill -0 "$(cat "$FB_DIR/pid")" 2>/dev/null
}
A="S_A\tshop.test\tann\t$VH\n"

ph push "$A"
check "056: push: a new item" got 0 'S_A\tcreated'
export V
check "056: push: the exact value arrives" perl -MJSON::PP -MEncode -0777 -e 'open my $f, "<", $ARGV[0] or exit 1; exit !(decode_json(<$f>)->{"shop.test ann"} eq decode("UTF-8", $ENV{V}))' "$FB_DIR/db.json"
check "056: push: no value in the arguments of the browser" bash -c 'grep -q -- --headless "$1" && ! grep -qF -e "99\$x" -e "$2" "$1"' _ "$FB_DIR/argv" "$VH"
check "056: push: the code window gets the names, no value" test "$(cat "$TMP/code-args")" = "x push S_A"
check "056: push: the profile permits only our extension" grep -q 'chrome-extension:.*pejdijmoenmkgeppbflobdenhhabjlaj' "$FB_DIR/host.json"
check "056: push: the browser stops and its profile is deleted" clean
ph push "$A"
check "056: push: the same value writes nothing" bash -c '[ "$1" = 0 ] && grep -q "^S_A.unchanged$" "$2" && ! grep -qx push "$3"' _ $rc "$TMP/out" "$FB_DIR/calls"
ph push "S_A\tshop.test\tann\t6e6577\nS_B\tshop.test\tbob\t6232\n"
check "056: push: two items, a changed and a new one" got 0 'S_A\tupdated\nS_B\tcreated'
ph status "S_A\tshop.test\tann\t6e6577\nS_B\tshop.test\tbob\t7878\nS_C\tshop.test\tcat\t7878\n"
check "056: status: in sync, differs, missing" got 0 'S_A\tin sync\nS_B\tdiffers\nS_C\tmissing'
ph pull "S_A\tshop.test\tann\nS_C\tshop.test\tcat\n"
check "056: pull: the value as hex, missing" got 0 'S_A\ttaken\t6e6577\nS_C\tmissing'
FB=two ph pull "S_A\tshop.test\tann\n"
check "056: pull: two items are ambiguous, no value" got 0 'S_A\tambiguous'
FB=locked ph status "S_A\tshop.test\tann\t6e6577\n"
check "056: status: an unknown answer is a failure, not missing" got 1 'S_A\tfailed'
FB=locked ph pull "S_A\tshop.test\tann\n"
check "056: pull: an unknown answer is a failure, not missing" got 1 'S_A\tfailed'
FB=refuses ph push "S_D\tshop.test\tdan\t6464\n"
check "056: push: Passwords refuses" got 1 'S_D\tfailed'
FB=forgets ph push "S_D\tshop.test\tdan\t6464\n"
check "056: push: an item that is not there after the write" got 1 'S_D\tnot stored'
FB=timeout ph push "S_D\tshop.test\tdan\t6464\nS_E\tshop.test\teve\t6565\n"
check "056: push: after an error of one item the next one is tried" got 1 'S_D\tfailed\nS_E\tfailed'
FB_CODE=000000 ph push "$A"
check "056: a wrong code: exit 5, no item" bash -c '[ "$1" = 5 ] && [ ! -s "$2" ] && grep -q "wrong code" "$3"' _ $rc "$TMP/out" "$TMP/err"
FB_CODE=12ab ph push "$A"
check "056: a code that is not 6 digits: exit 5" got 5 ''
ph push "$A" /usr/bin/false
check "056: no code: exit 4, no item" got 4 ''
ph push "$A" "$TMP/none"
check "056: a code command that does not start: exit 4" got 4 ''
check "056: an error leaves no browser and no profile" clean
# "dies": the pipe can close before the write or before the read
for m in dies:"the browser" other-id:"another ID" error:"not allowed"; do
  FB="${m%%:*}" ph push "$A"
  check "056: the browser: ${m%%:*}: exit 1 with the reason" bash -c '[ "$1" = 1 ] && [ ! -s "$2" ] && grep -q "$4" "$3"' _ $rc "$TMP/out" "$TMP/err" "${m#*:}"
done

# a signal while the code is asked
printf '#!/bin/bash\necho $$ > "%s/asked"\nexec sleep 20\n' "$TMP" > "$TMP/slow"; chmod +x "$TMP/slow"
printf '%b' "$A" > "$TMP/in"
"$PH" push --extension "$ROOT/helper/passwords/extension" --code-command "$TMP/slow" < "$TMP/in" >/dev/null 2>&1 & sig=$!
for _ in $(seq 100); do [ ! -s "$TMP/asked" ] || break; sleep 0.1; done
kill -TERM $sig; wait $sig 2>/dev/null; rc=$?
kill "$(cat "$TMP/asked")" 2>/dev/null
check "056: a signal ends with 143" test $rc = 143
check "056: a signal stops the browser and deletes the profile" clean

ph push "A\tshop.test\tu\n"
check "056: input: a line with 3 fields: exit 2" test $rc = 2
ph push "A b\tshop.test\tu\t61\n"
check "056: input: a bad name: exit 2" test $rc = 2
ph push "A\tshop.test\t\t61\n"
check "056: input: no user: exit 2" test $rc = 2
ph push "A\tshop.test\tu\tff\n"
check "056: input: a value that is not UTF-8: exit 2" test $rc = 2

if swiftc -swift-version 5 "$ROOT/helper/passwords/main.swift" -o "$TMP/pw-release" 2>/dev/null; then
  check "056: no test browser in a release build" bash -c 'strings - "$2" | grep -q SECRET_PASSWORDS_TEST && strings - "$1" | grep -q NativeMessagingHosts && ! strings - "$1" | grep -q SECRET_PASSWORDS_TEST' _ "$TMP/pw-release" "$PH"
else
  bad "056: a release build of the Passwords helper"
fi
finish
