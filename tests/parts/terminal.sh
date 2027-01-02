#!/bin/bash
# 056: a person at a terminal: a new keychain, the password questions, hidden values.
# tests/run.sh runs this file.
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"
seed

tty_() { /usr/bin/python3 "$ROOT/tests/on-terminal.py" "$@"; }
# The search list of the user stays as it is: this security only notes a change of the list.
mkdir -p "$TMP/sbin"
cat > "$TMP/sbin/security" <<EOF
#!/bin/bash
if [ "\$1" = list-keychains ]; then
  if [[ " \$* " == *" -s "* ]]; then printf '%s\n' "\$@" > "$TMP/list-set"; else printf '    "/fict/login.keychain-db"\n'; cat "$TMP/list-more"; fi
  exit 0
fi
exec /usr/bin/security "\$@"
EOF
chmod +x "$TMP/sbin/security"; : > "$TMP/list-more"
KN="$TMP/new.keychain-db"
trap 'security delete-keychain "$KN" 2>/dev/null; security delete-keychain "$TMP/test.keychain-db" 2>/dev/null; rm -rf "$TMP"' EXIT
init() { PATH="$TMP/sbin:$PATH" SECRET_KEYCHAIN="$KN" tty_ "$@" -- "$SECRET" init 2>"$TMP/tty"; }

init 'Kc-pass "1"' 'other'; rc=$?
check "056: init: different passwords make no keychain" bash -c '[ "$1" = 1 ] && grep -q "do not match" "$2" && [ ! -e "$3" ]' _ $rc "$TMP/tty" "$KN"
init ''; rc=$?
check "056: init: an empty password is refused" bash -c '[ "$1" = 1 ] && grep -q "empty password" "$2" && [ ! -e "$3" ]' _ $rc "$TMP/tty" "$KN"
init 'Kc-pass "1"' 'Kc-pass "1"'; rc=$?
check "056: init: makes the keychain" bash -c '[ "$1" = 0 ] && [ -f "$2" ] && grep -q "^created: " "$3"' _ $rc "$KN" "$TMP/tty"
check "056: init: the password is not shown" bash -c '! grep -q Kc-pass "$1"' _ "$TMP/tty"
check "056: init: the search list keeps the old entries" test "$(paste -sd'|' "$TMP/list-set")" = "list-keychains|-d|user|-s|/fict/login.keychain-db|$KN"
check "056: init: the keychain locks itself" bash -c 'security show-keychain-info "$1" 2>&1 | grep -q "lock-on-sleep timeout=28800s"' _ "$KN"
printf '    "%s"\n' "$KN" > "$TMP/list-more"; rm -f "$TMP/list-set"
init; rc=$?
check "056: init: a second run changes nothing" bash -c '[ "$1" = 0 ] && grep -q "^ready: " "$2" && [ ! -e "$3" ]' _ $rc "$TMP/tty" "$TMP/list-set"

export SECRET_KEYCHAIN="$KN"
# Without the helper, security asks for a locked keychain in a window of macOS and waits for it.
if ! swiftc -swift-version 5 -D SECRET_TEST "$ROOT/helper/secret-auth.swift" -o "$TMP/auth" 2>/dev/null; then
  echo "skip  056: unlock: no swiftc"
  finish; exit
fi
export SECRET_AUTH_HELPER="$TMP/auth"
printf '%s' kn-value | s set KN_A 2>/dev/null
s lock 2>/dev/null
check "056: a locked keychain and nobody to ask: no value" bash -c '! "$1" get KN_A </dev/null' _ "$SECRET"
tty_ wrong1 'Kc-pass "1"' -- "$SECRET" unlock 2>"$TMP/tty"; rc=$?
check "056: unlock: a wrong password, then the right one" bash -c '[ "$1" = 0 ] && grep -q "wrong password" "$2" && grep -q "^unlocked" "$2"' _ $rc "$TMP/tty"
check "056: unlock: the value is there" test "$(s get KN_A </dev/null)" = kn-value
s lock 2>/dev/null
tty_ w1 w2 w3 -- "$SECRET" unlock 2>"$TMP/tty"; rc=$?
check "056: unlock: three wrong passwords end it" bash -c '[ "$1" = 1 ] && grep -q "keychain is locked" "$2"' _ $rc "$TMP/tty"
security unlock-keychain -p 'Kc-pass "1"' "$KN"

tty_ "$TRICKY" -- "$SECRET" set KN_T 2>"$TMP/tty"; rc=$?
check "056: set: a hidden value from the terminal, exact" test "$(s get KN_T)" = "$TRICKY"
check "056: set: the terminal does not show it" bash -c '[ "$1" = 0 ] && grep -q "Value for KN_T" "$2" && ! grep -q "p@ss" "$2"' _ $rc "$TMP/tty"

tty_ '  two spaces  ' -- "$SECRET" set KN_SP 2>/dev/null
check "057: hidden input keeps the spaces at the ends" test "$(s get KN_SP)" = '  two spaces  '
tty_ 'backup-pass-one' 'backup-pass-two' -- "$SECRET" export "$TMP/tty.bak" 2>"$TMP/tty"; rc=$?
check "056: export: different backup passwords write no file" bash -c '[ "$1" = 1 ] && [ ! -e "$2" ] && [ ! -e "$2.tmp" ]' _ $rc "$TMP/tty.bak"
tty_ 'short' 'short' -- "$SECRET" export "$TMP/tty.bak" 2>/dev/null; rc=$?
check "056: export: a short backup password is refused" bash -c '[ "$1" = 1 ] && [ ! -e "$2" ]' _ $rc "$TMP/tty.bak"
tty_ 'backup-pass-one' 'backup-pass-one' -- "$SECRET" export "$TMP/tty.bak" 2>/dev/null
s rm KN_A 2>/dev/null
tty_ 'backup-pass-one' -- "$SECRET" restore "$TMP/tty.bak" 2>/dev/null
check "056: export and restore with the password from the terminal" test "$(s get KN_A)" = kn-value
mkdir "$TMP/ro"; chmod 500 "$TMP/ro"
printf 'backup-pass-one\n' | s export --pass-stdin "$TMP/ro/x.bak" 2>"$TMP/err"; rc=$?
check "056: export: a folder without write access is an error" bash -c '[ "$1" = 1 ] && grep -q "encryption failed" "$2"' _ $rc "$TMP/err"
check "056: a log that cannot be written is a warning, the value comes" bash -c 'v="$(SECRET_LOG="$3/no/x.log" "$1" get KN_A 2>"$2")"; [ "$v" = kn-value ] && grep -q "cannot write log" "$2"' _ "$SECRET" "$TMP/err" "$TMP/ro"
chmod 700 "$TMP/ro"

out="$(tty_ 123456 -- "$SECRET" __passwords-code status KN_A 2>"$TMP/tty")"
check "056: the code of macOS from the terminal" bash -c '[ "$1" = 123456 ] && grep -q "Compare KN_A with Passwords" "$2"' _ "$out" "$TMP/tty"

ln -s "$SECRET" "$TMP/abs"; mkdir -p "$TMP/links"; ln -s ../abs "$TMP/links/rel"
check "056: the command finds its folder through links" bash -c '"$1" ls | grep -qx KN_A' _ "$TMP/links/rel"
finish
