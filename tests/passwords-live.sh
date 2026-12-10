#!/bin/bash
# Live check of secret passwords (046) against the real Passwords app. It runs only with
# SECRET_PASSWORDS_LIVE=1: a human types three codes that macOS shows. It uses a temporary keychain
# and the item secret-cli-live on secret-cli-test.example.com. The protocol cannot delete an item,
# so remove that item in Passwords by hand after the run.
set -u
[ "${SECRET_PASSWORDS_LIVE:-}" = 1 ] || { echo "skip: set SECRET_PASSWORDS_LIVE=1 to write to the real Passwords" >&2; exit 0; }
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SECRET="$ROOT/bin/secret"
TMP="$(mktemp -d)"
export SECRET_KEYCHAIN="$TMP/live.keychain-db" SECRET_LOG="$TMP/access.log" SECRET_NAMES_CACHE="$TMP/names"
export SECRET_PASSWORDS_LINKS="$TMP/links"
trap 'security delete-keychain "$SECRET_KEYCHAIN" 2>/dev/null; rm -rf "$TMP"' EXIT
printf 'create-keychain -p "live" "%s"\n' "$SECRET_KEYCHAIN" | security -i >/dev/null
security unlock-keychain -p live "$SECRET_KEYCHAIN"
"$ROOT/helper/passwords/build.sh" Release "$ROOT/build" >/dev/null || { echo "FAIL  build of the helper" >&2; exit 1; }
pass=0 fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok    $d"; pass=$((pass + 1)); else echo "FAIL  $d"; fail=$((fail + 1)); fi; }
SITE=secret-cli-test.example.com USER_NAME=secret-cli-live

"$SECRET" gen -l 24 -s alnum -c "test of secret passwords" LIVE_A 2>/dev/null
echo "1/3: push. Type the code that macOS shows." >&2
out="$("$SECRET" passwords push LIVE_A --site "$SITE" --user "$USER_NAME" 2>&1)"
check "push: created or updated" grep -qE '^(created|updated): LIVE_A -> ' <<< "$out"
echo "2/3: status. Type the next code." >&2
out="$("$SECRET" passwords status LIVE_A 2>&1)"
check "status: in sync" grep -qE '^LIVE_A +in sync ' <<< "$out"
echo "3/3: pull. Type the next code." >&2
"$SECRET" passwords pull LIVE_B --site "$SITE" --user "$USER_NAME" >/dev/null 2>&1
check "pull: the value from Passwords is the value of push" \
  "$SECRET" run LIVE_A LIVE_B -- sh -c '[ -n "$LIVE_A" ] && [ "$LIVE_A" = "$LIVE_B" ]'
check "the log has no value" bash -c "! \"$SECRET\" run LIVE_A -- sh -c 'grep -qF \"\$LIVE_A\" \"$SECRET_LOG\"'"
echo
echo "passed: $pass, failed: $fail"
echo "Remove the item $USER_NAME on $SITE in Passwords by hand." >&2
[ "$fail" -eq 0 ]
