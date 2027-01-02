# shellcheck shell=bash disable=SC2034
# Common start of the test files in tests/parts: a temporary keychain, the check functions and the
# shared fixtures. Each file runs in its own process with its own $TMP, so the files can run at
# the same time.
set -uo pipefail
export SECRET_NO_DIALOG=1
unset SECRET_RUN_MASK CLAUDECODE

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SECRET="$ROOT/bin/secret"
TMP="$(mktemp -d)"
export SECRET_KEYCHAIN="$TMP/test.keychain-db"
export SECRET_LOG="$TMP/access.log"
export SECRET_NAMES_CACHE="$TMP/names"
# 056: rm and mv change this file. Without the line the tests changed the links of the user.
export SECRET_PASSWORDS_LINKS="$TMP/pw-links"
trap 'security delete-keychain "$SECRET_KEYCHAIN" 2>/dev/null; rm -rf "$TMP"' EXIT
printf 'create-keychain -p "test" "%s"\n' "$SECRET_KEYCHAIN" | security -i >/dev/null

pass=0; fail=0
ok() { pass=$((pass + 1)); echo "ok    $1"; }
bad() { fail=$((fail + 1)); echo "FAIL  $1"; }
check() { local name="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi; }
s() { "$SECRET" "$@"; }

TRICKY='p@ss "q" \y $z `w` '\''s'\'''

PW='correct horse battery'
HOOK="$ROOT/hooks/claude-pretooluse.sh"
KC2="$TMP/second.keychain-db"
REAL_HELPER="$ROOT/build/secret-auth"
hook() { perl -MJSON::PP -e 'print encode_json({tool_name => "Bash", tool_input => {command => $ARGV[0]}})' "$1" | "$HOOK" 2>/dev/null; }

# Fixtures that more than one file uses.
seed() {
  cd "$TMP" || exit 1
  printf '%s' second | s set T_B 2>/dev/null
  # the clipboard and gh are replaced by files
  export SECRET_PBCOPY="cat > '$TMP/clip'" SECRET_PBPASTE="cat '$TMP/clip'"
  cat > "$TMP/gh" <<EOF
#!/bin/bash
printf '%s\n' "\$*" > '$TMP/gh-args'
cat > '$TMP/gh-in'
EOF
  chmod +x "$TMP/gh"
  printf '%s' 'gh-value-1' | s set G_A 2>/dev/null
}

# The last line of each file. The runner reads it.
finish() {
  echo "passed: $pass, failed: $fail"
  [ "$fail" -eq 0 ]
}
