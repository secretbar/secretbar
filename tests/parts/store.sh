#!/bin/bash
# The Secure Enclave store and its agent. Run all files with tests/run.sh, or this one alone.
. "$(dirname "$0")/../lib.sh"
seed

# --- 017, 018: Secure Enclave store on the test build of the helper (software key, Touch ID is an answer from a file)
TS_DIR="$ROOT/build/test"
TV="$TS_DIR/secret-vault-test"
if [ ! -x "$TV" ] || [ "$(cat "$TS_DIR/secret-vault-test.src-sha256" 2>/dev/null)" != "$(shasum -a 256 "$ROOT/helper/store/main.swift" | cut -d' ' -f1)" ]; then
  "$ROOT/helper/store/build.sh" Test "$TS_DIR" >/dev/null 2>&1 || rm -f "$TV"
fi
if [ ! -x "$TV" ]; then
  echo "skip  017: no test build of the store helper (swiftc is needed)"
else
  export SECRET_TEST_STORE="vrun$$" SECRET_TEST_STATE="$TMP/vs"
  export SECRET_TEST_AUTH="$TMP/v-auth" SECRET_TEST_AUTH_LOG="$TMP/v-auth-log" SECRET_TEST_VALUE_LOG="$TMP/v-value-log"
  trap 'for st in "vrun$$" "mig$$"; do SECRET_TEST_STORE="$st" "$TV" wipe 2>/dev/null; done; security delete-keychain "$SECRET_KEYCHAIN" "$KC5" "$KC6" 2>/dev/null; rm -rf "$TMP"' EXIT
  echo allow > "$SECRET_TEST_AUTH"
  vcalls() { [ -f "$SECRET_TEST_AUTH_LOG" ] && wc -l < "$SECRET_TEST_AUTH_LOG" | tr -d ' ' || echo 0; }

  KC6="$TMP/m.keychain-db"
  printf 'create-keychain -p "test" "%s"\n' "$KC6" | security -i >/dev/null
  sm() { SECRET_TEST_STORE="mig$$" SECRET_KEYCHAIN="$KC6" SECRET_VAULT_HELPER="$TV" SECRET_STORE_MODE="$TMP/m-mode" \
    SECRET_NO_DIALOG= "$SECRET" "$@"; }
  SM="$(declare -f sm); TV='$TV' TMP='$TMP' KC6='$KC6' SECRET='$SECRET'"
  printf '%s' "$TRICKY" | sm set -c 'Пароль «main»' D_A 2>/dev/null
  echo second-value | sm set -x 2031-01-01 D_B 2>/dev/null
  echo third-value | sm set D_C 2>/dev/null
  before="$(sm ls -l)"
  check "018: migrate refuses a test keychain without SECRET_STORE_MODE" bash -c \
    "! echo '$PW' | SECRET_TEST_STORE='mig$$' SECRET_KEYCHAIN='$KC6' SECRET_VAULT_HELPER='$TV' '$SECRET' migrate --backup '$TMP/x.bak' --pass-stdin"
  out="$(echo short | sm migrate --backup "$TMP/short.bak" --pass-stdin 2>&1)"
  check "018: migrate with a short backup password changes nothing" bash -c "grep -q 'nothing changed' <<< '$out' && [ ! -e '$TMP/short.bak' ] && [ ! -e '$TMP/m-mode' ]"
  out="$(echo "$PW" | sm migrate --backup "$TMP/m.bak" --pass-stdin 2>&1)"
  check "018: migrate moves 3 secrets" bash -c "grep -q 'migrate: 3 secrets in the secure enclave store' <<< '$out'"
  check "018: migrate writes the backup first" test -s "$TMP/m.bak"
  check "018: migrate removes the old copies" bash -c "grep -q 'secrets are removed from' <<< '$out' && [ -z \"\$(SECRET_KEYCHAIN='$KC6' '$SECRET' ls)\" ]"
  check "018: mode file" test "$(cat "$TMP/m-mode")" = vault
  check "018: ls -l as before" test "$(sm ls -l)" = "$before"
  check "018: values as before" test "$(sm get D_B)" = second-value
  check "018: special characters moved" test "$(sm get D_A)" = "$TRICKY"
  check "018: migrate again is refused" bash -c "$SM; ! echo '$PW' | sm migrate --backup '$TMP/y.bak' --pass-stdin"
  echo dp > "$TMP/m-mode"
  check "018: an old dp mode file is an error" bash -c "$SM; out=\$(sm ls 2>&1); [ \$? -ne 0 ] && [[ \$out == *'data protection store is gone'* ]]"
  echo vault > "$TMP/m-mode"
  out="$(sm migrate --back 2>&1)"
  check "018: migrate --back moves 3 secrets" bash -c "grep -q 'migrate: 3 secrets back' <<< '$out' && [ ! -e '$TMP/m-mode' ]"
  check "018: --back keeps comments, dates and values" bash -c "[ \"\$(SECRET_KEYCHAIN='$KC6' '$SECRET' ls -l)\" = '$before' ] && [ \"\$(SECRET_KEYCHAIN='$KC6' '$SECRET' get D_B)\" = second-value ]"
  check "018: --back empties the store" bash -c "[ -z \"\$(SECRET_TEST_STORE='mig$$' '$TV' list)\" ]"
  SECRET_TEST_STORE="mig$$" "$TV" wipe 2>/dev/null

  KC5="$TMP/v.keychain-db"
  printf 'create-keychain -p "test" "%s"\n' "$KC5" | security -i >/dev/null
  echo vault > "$TMP/v-mode"
  sv() { SECRET_KEYCHAIN="$KC5" SECRET_VAULT_HELPER="$TV" SECRET_STORE_MODE="$TMP/v-mode" SECRET_NO_DIALOG= "$SECRET" "$@"; }
  SV="$(declare -f sv); TV='$TV' TMP='$TMP' KC5='$KC5' SECRET='$SECRET'"
  VF="$SECRET_TEST_STATE/vault-$SECRET_TEST_STORE"
  : > "$SECRET_TEST_AUTH_LOG"; rm -f "$SECRET_TEST_VALUE_LOG"

  "$TV" policy init 1800
  printf '%s' "$TRICKY" | sv set -c 'Пароль «vault»' V_A 2>/dev/null
  echo second-value | sv set -x 2031-01-01 V_B 2>/dev/null
  echo third-value | sv set V_C 2>/dev/null
  check "017: set and ls -l" bash -c "$SV; sv ls -l | grep -q '^V_A  *Пароль «vault»\$' && sv ls -l | grep -q '^V_B  *2031-01-01'"
  check "017: the file hides names, comments and values" bash -c "[ -s '$VF' ] && ! grep -qa -e V_A -e second-value -e vault '$VF'"
  check "017: no warning, status names the store" bash -c "$SV; [ -z \"\$(sv ls 2>&1 >/dev/null)\" ] && sv touchid status | grep -q '^touchid: on, 1800s idle, grace .*, store: secure enclave\$'"

  n="$(vcalls)"
  sv ls >/dev/null; sv has V_A; sv ls --expiring 9999 >/dev/null; printf 'A=secret:V_A\nB=secret:V_B\nPORT=1\n' > v.env
  check "017: check" bash -c "$SV; sv check v.env | grep -c '^ok' | grep -qx 2"
  echo temp | sv set V_TMP 2>/dev/null; sv rm V_TMP 2>/dev/null
  sv touchid status >/dev/null; sv note V_C 'meta only' 2>/dev/null; sv expire V_C 2040-01-01 2>/dev/null
  check "017: ls, has, check, set, rm, status, note, expire without a question" test "$(vcalls)" = "$n"
  check "011: no value opened for them" test ! -s "$SECRET_TEST_VALUE_LOG"
  check "017: note and expire written" bash -c "$SV; sv ls -l | grep -q '^V_C  *2040-01-01 meta only\$'"
  check "017: rm removes" bash -c "$SV; ! sv has V_TMP"
  check "017: set keeps the comment" bash -c "$SV; echo new | sv set V_A 2>/dev/null; sv ls -l | grep -q '^V_A  *Пароль «vault»\$'"
  printf '%s' "$TRICKY" | sv set V_A 2>/dev/null

  sv lock 2>/dev/null; n="$(vcalls)"
  check "017: get" test "$(sv get V_C)" = third-value
  check "017: special characters kept" test "$(sv get V_A)" = "$TRICKY"
  check "017: second get in grace asks nothing" test "$(vcalls)" = "$((n + 1))"
  sv lock 2>/dev/null; n="$(vcalls)"
  check "017: run with two names asks once" bash -c "[ \"\$($SV; sv run V_B X=V_C -- sh -c 'printf \"%s %s\" \"\$V_B\" \"\$X\"')\" = 'second-value third-value' ] && [ \$(wc -l < '$SECRET_TEST_AUTH_LOG') -eq $((n + 1)) ] && tail -1 '$SECRET_TEST_AUTH_LOG' | grep -qE '^use V_B V_C for a shell command( in [A-Za-z0-9._-]+)?\$'"
  echo changed-value | sv set V_B 2>/dev/null
  check "017: a changed value is read again" test "$(sv get V_B)" = changed-value
  echo second-value | sv set V_B 2>/dev/null
  sv lock 2>/dev/null
  check "017: SECRET_NO_DIALOG=1 stops get" bash -c "out=\$(SECRET_NO_DIALOG=1 SECRET_KEYCHAIN='$KC5' SECRET_VAULT_HELPER='$TV' SECRET_STORE_MODE='$TMP/v-mode' '$SECRET' get V_A 2>/dev/null); [ \$? -ne 0 ] && [ -z \"\$out\" ]"
  echo deny > "$SECRET_TEST_AUTH"
  check "017: refusal stops get without output" bash -c "out=\$($SV; sv get V_A 2>/dev/null); [ \$? -ne 0 ] && [ -z \"\$out\" ]"
  check "017: refusal stops run" bash -c "$SV; ! sv run V_A -- echo ran"
  check "017: note works after a refusal (no Touch ID)" bash -c "$SV; sv note V_A x"
  check "017: grace change needs a confirmation" bash -c "$SV; ! sv touchid grace 0"
  echo allow > "$SECRET_TEST_AUTH"
  sv note V_A 'Пароль «vault»' 2>/dev/null

  sv gen -c generated V_G 2>/dev/null
  check "017: gen" bash -c "[ \$($SV; sv get V_G | wc -c) -eq 33 ]"
  sv mv V_G V_G2 2>/dev/null
  check "017: mv" bash -c "$SV; sv has V_G2 && ! sv has V_G"
  sv rm V_G2 2>/dev/null
  check "017: copy" bash -c "$SV; sv copy V_B 1 2>/dev/null && [ \"\$(cat '$TMP/clip')\" = second-value ]"
  printf 'IMP_X=imported-value\nIMP_Y=other value\n' > vimp.env
  sv import -p V_ vimp.env 2>/dev/null
  check "017: import stores and rewrites" bash -c "grep -qx 'IMP_X=secret:V_IMP_X' vimp.env && [ \"\$($SV; sv get V_IMP_Y)\" = 'other value' ]"
  sv rm V_IMP_X 2>/dev/null; sv rm V_IMP_Y 2>/dev/null
  check "017: touchid off is refused" bash -c "$SV; ! sv touchid off"
  check "017: grace over 3600 is refused" bash -c "$SV; ! sv touchid grace 4000"
  # shellcheck disable=SC2016
  printf '#!/bin/bash\n[ "$1" != kind ] || echo test\n[ "$1" != lock ]\n' > "$TMP/bad-helper"; chmod +x "$TMP/bad-helper"
  out="$(SECRET_KEYCHAIN="$KC5" SECRET_VAULT_HELPER="$TMP/bad-helper" SECRET_STORE_MODE="$TMP/v-mode" "$SECRET" lock 2>&1)"; rc=$?
  check "057: lock with a helper that fails is an error" bash -c '[ "$1" != 0 ] && [[ "$2" == "secret: not locked: "* ]]' _ "$rc" "$out"
  check "017: unlock and init do nothing" bash -c "$SV; sv unlock && sv init"

  sv touchid grace 0 2>/dev/null
  n="$(vcalls)"; sv get V_A >/dev/null; sv get V_A >/dev/null
  check "017: grace 0 asks each time" test "$(vcalls)" = "$((n + 2))"
  sv touchid grace 1800 2>/dev/null

  # --- 014: copy with a concealed type (test clipboard, not the system one), status
  export SECRET_TEST_PASTEBOARD="secretcli.test.$$"
  printf 'clip-check' | "$TV" clip
  check "014: clip marks the value concealed" test "$("$TV" test-paste)" = "concealed clip-check"
  printf '' | "$TV" clip
  check "014: empty clip clears" test "$("$TV" test-paste)" = "plain "
  check "014: status without an agent" bash -c "'$TV' lock; '$TV' status | grep -qE '^ok off grace=[0-9]+\$'"
  sv get V_A >/dev/null
  check "014: status with an active grace" bash -c "'$TV' status | grep -qE '^ok active [0-9]+ [0-9]+ [0-9]+ grace=[0-9]+\$'"
  unset SECRET_TEST_PASTEBOARD

  # --- 010: sliding grace
  sv touchid grace 2 2>/dev/null
  sv lock 2>/dev/null; n="$(vcalls)"
  for i in 1 2 3 4; do sv get V_A >/dev/null; sleep 1; done
  check "010: requests closer than the idle time ask once" test "$(vcalls)" = "$((n + 1))"
  check "010: status shows the active grace" bash -c "$SV; sv touchid status | grep -q '^touchid: on, 2s idle, grace active: [0-9]*s left'"
  sleep 3; sv get V_A >/dev/null
  check "010: the idle time asks again" test "$(vcalls)" = "$((n + 2))"
  sv lock 2>/dev/null
  check "010: status after lock" bash -c "$SV; sv touchid status | grep -q '^touchid: on, 2s idle, grace off'"
  export SECRET_TEST_MAX_GRACE=3
  n="$(vcalls)"
  for i in 1 2 3 4 5; do sv get V_A >/dev/null; sleep 1; done
  check "010: the limit asks again during requests" test "$(vcalls)" = "$((n + 2))"
  unset SECRET_TEST_MAX_GRACE
  sv lock 2>/dev/null; sv touchid grace 1800 2>/dev/null
  n="$(vcalls)"; sv get V_A >/dev/null
  "$TV" test-lock; sleep 0.5; sv get V_A >/dev/null
  check "010: a screen lock ends the grace" test "$(vcalls)" = "$((n + 2))"
  export SECRET_TEST_CONTEXT_FRESH=1
  sv lock 2>/dev/null; n="$(vcalls)"
  sv get V_A >/dev/null; sleep 2
  check "010: after the context age a value comes from memory" bash -c "[ \"\$($SV; sv get V_B)\" = second-value ] && [ \$(wc -l < '$SECRET_TEST_AUTH_LOG') -eq $((n + 1)) ]"
  sv note V_A 'memory note' 2>/dev/null
  check "010: note needs no question" test "$(vcalls)" = "$((n + 1))"
  check "010: note keeps the value" test "$(sv get V_A)" = "$TRICKY"
  echo changed-value | sv set V_B 2>/dev/null
  check "010: a changed item is read again after a question" bash -c "[ \"\$($SV; sv get V_B)\" = changed-value ] && [ \$(wc -l < '$SECRET_TEST_AUTH_LOG') -eq $((n + 2)) ]"
  check "010: the new value then comes from memory" bash -c "[ \"\$($SV; sv get V_B)\" = changed-value ] && [ \$(wc -l < '$SECRET_TEST_AUTH_LOG') -eq $((n + 2)) ]"
  unset SECRET_TEST_CONTEXT_FRESH
  sv lock 2>/dev/null
  echo second-value | sv set V_B 2>/dev/null
  sv note V_A 'Пароль «vault»' 2>/dev/null
  check "011: only the agent opens values" bash -c "! grep -v '^agent ' '$SECRET_TEST_VALUE_LOG'"

  # --- 026: agent lease (a locked screen and a sleep end the grace, not the lease)
  echo x-value | sv set V_X 2>/dev/null
  sv lock 2>/dev/null
  n="$(vcalls)"
  out="$(sv lease --for 6h V_B V_C 2>&1)"
  check "026: lease prints the end and the names" bash -c "[[ '$out' =~ ^leased\ until\ 20[0-9][0-9]-[0-9]{2}-[0-9]{2}\ [0-9]{2}:[0-9]{2}:\ V_B,\ V_C\$ ]]"
  check "026: lease asks Touch ID once and names the names and the term" bash -c "[ \$(wc -l < '$SECRET_TEST_AUTH_LOG') -eq $((n + 1)) ] && tail -1 '$SECRET_TEST_AUTH_LOG' | grep -qx 'lease V_B, V_C for 6h'"
  out="$(sv lease status 2>&1)"
  check "026: lease status shows names and the end, no values" bash -c "[ \$(grep -cE '^V_[BC]	[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}\$' <<< '$out') -eq 2 ] && [[ '$out' != *second-value* ]] && [[ '$out' != *third-value* ]]"
  n="$(vcalls)"
  check "026: a leased name needs no Touch ID with an open screen" bash -c "$SV; [ \"\$(sv run V_B -- sh -c 'printf %s \"\$V_B\"')\" = second-value ] && [ \$(wc -l < '$SECRET_TEST_AUTH_LOG') -eq $n ]"
  "$TV" test-lock
  check "026: SC-001 a leased name is read after a screen lock without Touch ID" bash -c "$SV; [ \"\$(sv run V_C -- sh -c 'printf %s \"\$V_C\"')\" = third-value ] && [ \$(wc -l < '$SECRET_TEST_AUTH_LOG') -eq $n ]"
  t0="$(perl -MTime::HiRes=time -e 'printf "%.3f", time')"
  out="$(sv run V_A -- true 2>&1)"; rc=$?
  t1="$(perl -MTime::HiRes=time -e 'printf "%.3f", time')"
  check "026: SC-001 a name outside the lease fails at once with not leased" bash -c "[ $rc -ne 0 ] && [[ '$out' == *'not leased: V_A'* ]] && [ \$(wc -l < '$SECRET_TEST_AUTH_LOG') -eq $n ] && perl -e 'exit(($t1 - $t0) < 1 ? 0 : 1)'"
  out="$(sv run V_A V_X V_B -- true 2>&1)"
  check "026: not leased names all of them, and only them" bash -c "[[ '$out' == *'not leased: V_A, V_X'* ]] && [[ '$out' != *V_B,* ]]"
  out="$(sv get V_A 2>&1)"
  check "026: get outside the lease on a locked screen" bash -c "[[ '$out' == *'not leased: V_A'* ]] && [[ '$out' != *vault-value* ]]"
  check "026: lease on a locked screen is refused without Touch ID" bash -c "$SV; out=\$(sv lease V_A 2>&1); [ \$? -ne 0 ] && [[ \$out == *'the screen is locked'* ]] && [ \$(wc -l < '$SECRET_TEST_AUTH_LOG') -eq $n ]"
  "$TV" test-sleep
  check "026: SC-001 a sleep keeps the lease" bash -c "$SV; [ \"\$(sv run V_B -- sh -c 'printf %s \"\$V_B\"')\" = second-value ] && [ \$(wc -l < '$SECRET_TEST_AUTH_LOG') -eq $n ]"
  check "026: the status line of the helper has the lease" bash -c "'$TV' status | grep -qE '^ok off grace=[0-9]+ lease=2:[0-9]+\$'"
  "$TV" test-unlock
  check "026: a name outside the lease asks Touch ID again with an open screen" bash -c "$SV; sv get V_A >/dev/null && [ \$(wc -l < '$SECRET_TEST_AUTH_LOG') -eq $((n + 1)) ]"
  # the grace of a name outside the lease still ends at a screen lock
  n="$(vcalls)"
  sv get V_A >/dev/null; sv get V_A >/dev/null
  check "026: the grace serves the second request" test "$(vcalls)" = "$n"
  "$TV" test-lock; "$TV" test-unlock
  sv get V_A >/dev/null
  check "026: a screen lock still ends the grace for a name outside the lease" test "$(vcalls)" = "$((n + 1))"
  "$TV" test-sleep; sv get V_A >/dev/null
  check "026: a sleep still ends the grace for a name outside the lease" test "$(vcalls)" = "$((n + 2))"
  check "026: the leased name is still served after the grace ended" bash -c "$SV; [ \"\$(sv run V_B -- sh -c 'printf %s \"\$V_B\"')\" = second-value ] && [ \$(wc -l < '$SECRET_TEST_AUTH_LOG') -eq $((n + 2)) ]"
  # a new lease needs its own Touch ID, the grace does not stand in for it
  sv get V_A >/dev/null; n="$(vcalls)"
  sv lease V_X >/dev/null 2>&1
  check "026: a lease asks a new Touch ID in an active grace" test "$(vcalls)" = "$((n + 1))"
  check "026: leases add up" bash -c "$SV; [ \"\$(sv lease status | cut -f1 | tr '\n' ' ')\" = 'V_B V_C V_X ' ]"
  # the later end stays for a name that is leased again
  e1="$("$TV" lease-status | awk -F'\t' '$1 == "V_B" { print $2 }')"
  sv lease --for 1h V_B >/dev/null 2>&1
  e2="$("$TV" lease-status | awk -F'\t' '$1 == "V_B" { print $2 }')"
  check "026: the later end stays for a repeated name" bash -c "[ $((e2 - e1)) -ge -1 ] && [ $((e2 - e1)) -le 1 ] && [ $((e1 - $(date +%s))) -gt 20000 ]"
  # logs
  check "026: the log marks the reads from a lease" bash -c "awk -F'\t' '\$2 == \"run\" && \$5 ~ /lease=V_B/ { f = 1 } END { exit !f }' '$SECRET_LOG'"
  check "026: the log has the lease request" bash -c "awk -F'\t' '\$2 == \"lease\" && \$4 ~ /V_B V_C/ { f = 1 } END { exit !f }' '$SECRET_LOG'"
  check "026: the log marks get from a lease" bash -c "$SV; sv get V_B >/dev/null; awk -F'\t' '\$2 == \"get\" && \$4 == \"V_B\" && \$5 ~ /lease=V_B/ { f = 1 } END { exit !f }' '$SECRET_LOG'"
  check "026: the log has no values" bash -c "! grep -q -e second-value -e third-value '$SECRET_LOG'"
  # revoke
  "$TV" test-lock
  sv lease --revoke 2>"$TMP/revoke-err"
  check "026: SC-003 revoke says so" grep -qx 'lease revoked' "$TMP/revoke-err"
  check "026: SC-003 revoke ends the lease" bash -c "$SV; out=\$(sv run V_B -- true 2>&1); [ \$? -ne 0 ] && [[ \$out == *'not leased: V_B'* ]]"
  check "026: the log has the revoke" bash -c "awk -F'\t' '\$2 == \"lease-revoke\" { f = 1 } END { exit !f }' '$SECRET_LOG'"
  check "026: lease status after revoke" bash -c "$SV; out=\$(sv lease status 2>&1); [ \$? -eq 0 ] && [ \"\$out\" = 'no lease' ]"
  "$TV" test-unlock
  # lock ends the lease, also with an open screen
  sv lease V_B >/dev/null 2>&1
  sv lock 2>/dev/null
  check "026: SC-003 lock ends the lease" bash -c "$SV; [ \"\$(sv lease status 2>&1)\" = 'no lease' ]"
  # set and rm take the name out of the lease, the others stay
  sv lease V_B V_C V_X >/dev/null 2>&1
  "$TV" test-lock
  echo changed-value | sv set V_B 2>/dev/null
  check "026: SC-003 set takes the name out of the lease" bash -c "$SV; out=\$(sv run V_B -- true 2>&1); [ \$? -ne 0 ] && [[ \$out == *'not leased: V_B'* ]] && [ \"\$(sv run V_C -- sh -c 'printf %s \"\$V_C\"')\" = third-value ]"
  sv rm V_X 2>/dev/null
  check "026: SC-003 rm takes the name out of the lease" bash -c "$SV; ! sv run V_X -- true 2>/dev/null && [ \"\$(sv lease status | cut -f1)\" = V_C ]"
  "$TV" test-unlock
  echo second-value | sv set V_B 2>/dev/null
  sv lock 2>/dev/null
  # the limit of the term: continuous requests do not extend it, a sleep does not stop the clock
  export SECRET_TEST_MAX_LEASE=3
  sv lease --for 5h V_B >/dev/null 2>&1
  unset SECRET_TEST_MAX_LEASE
  "$TV" test-lock
  r=""
  for i in 1 2 3 4 5; do
    if sv run V_B -- true >/dev/null 2>&1; then r="${r}y"; else r="${r}n"; fi
    sleep 1
  done
  check "026: SC-002 the term ends the lease under continuous requests" bash -c "[[ '$r' == y*nn ]] && [[ '$r' != *ny* ]]"
  sv lock 2>/dev/null
  # refused Touch ID, bad calls
  echo deny > "$SECRET_TEST_AUTH"; n="$(vcalls)"
  out="$(sv lease V_B 2>&1)"; rc=$?
  check "026: SC-004 a refused Touch ID gives no lease" bash -c "[ $rc -ne 0 ] && [ \"\$($SV; sv lease status 2>&1)\" = 'no lease' ]"
  echo allow > "$SECRET_TEST_AUTH"; n="$(vcalls)"
  out="$(sv lease --for 25h V_B 2>&1)"; rc=$?
  check "026: SC-004 25h is refused before the dialog" bash -c "[ $rc -eq 64 ] && [[ '$out' == *'--for must be 1m..24h'* ]] && [ \"\$(cat '$SECRET_TEST_AUTH_LOG' | wc -l | tr -d ' ')\" = $n ]"
  check "026: --for 1441m and a bad form are refused" bash -c "$SV; ! sv lease --for 1441m V_B 2>/dev/null && ! sv lease --for 2d V_B 2>/dev/null && ! sv lease --for 0m V_B 2>/dev/null"
  check "026: --for 24h is accepted" bash -c "$SV; sv lease --for 24h V_B 2>/dev/null && sv lease --revoke 2>/dev/null"
  n="$(vcalls)"
  printf 'PLAIN=1\n# C=secret:V_B\n' > "$TMP/noref.env"
  out="$(sv lease -e "$TMP/noref.env" 2>&1)"; rc=$?
  check "026: SC-004 an env file without references is refused before the dialog" bash -c "[ $rc -eq 64 ] && [[ '$out' == *'lease needs NAME'* ]] && [ \"\$(cat '$SECRET_TEST_AUTH_LOG' | wc -l | tr -d ' ')\" = $n ]"
  check "026: lease without names is refused" bash -c "$SV; ! sv lease 2>/dev/null"
  out="$(sv lease V_NOPE 2>&1)"; rc=$?
  check "026: a missing name is refused before the dialog" bash -c "[ $rc -eq 3 ] && [[ '$out' == *'not found: V_NOPE'* ]] && [ \"\$(cat '$SECRET_TEST_AUTH_LOG' | wc -l | tr -d ' ')\" = $n ]"
  printf 'B=secret:V_B\nC=secret:V_C\nB2=secret:V_B\n' > "$TMP/refs.env"
  check "026: lease -e takes the names of the references" bash -c "$SV; sv lease -e '$TMP/refs.env' 2>/dev/null && [ \"\$(sv lease status | cut -f1 | tr '\n' ' ')\" = 'V_B V_C ' ]"
  check "026: SECRET_NO_DIALOG=1 gives no lease" bash -c "$SV; sv lock 2>/dev/null; out=\$(SECRET_NO_DIALOG=1 SECRET_KEYCHAIN='$KC5' SECRET_VAULT_HELPER='$TV' SECRET_STORE_MODE='$TMP/v-mode' '$SECRET' lease V_B 2>&1); [ \$? -eq 5 ] && [[ \$out == *SECRET_NO_DIALOG* ]] && [ \"\$(sv lease status 2>&1)\" = 'no lease' ]"
  for i in 1 2 3 4 5; do echo l-value | sv set V_L$i 2>/dev/null; done
  sv lease --for 1h V_B V_C V_L1 V_L2 V_L3 V_L4 V_L5 >/dev/null 2>&1
  check "026: a long list in the dialog shows five names and the rest as a count" bash -c "tail -1 '$SECRET_TEST_AUTH_LOG' | grep -qx 'lease V_B, V_C, V_L1, V_L2, V_L3 and 2 more for 1h'"
  for i in 1 2 3 4 5; do sv rm V_L$i 2>/dev/null; done
  sv lock 2>/dev/null
  echo allow > "$SECRET_TEST_AUTH"

  # --- 041: YOLO (one Touch ID of the owner; then no question and no term, also with a locked screen)
  sv lock 2>/dev/null
  check "041: yolo is off by default" bash -c "$SV; [ \"\$(sv yolo status)\" = 'yolo: off' ] && sv touchid status | grep -qx 'yolo: off'"
  n="$(vcalls)"
  out="$(sv yolo on 2>&1)"
  check "041: yolo on asks Touch ID once and says what it does" bash -c "[ \$(wc -l < '$SECRET_TEST_AUTH_LOG') -eq $((n + 1)) ] && tail -1 '$SECRET_TEST_AUTH_LOG' | grep -qx 'YOLO: agents use every secret with no Touch ID until secret yolo off' && [[ '$out' == *'yolo: on, 3 secrets'* ]]"
  check "041: status shows yolo" bash -c "$SV; [ \"\$(sv yolo status)\" = 'yolo: on (3 secrets)' ] && sv touchid status | grep -q '^yolo: on (3 secrets)'"
  check "041: the status line of the helper has yolo for SecretBar" bash -c "'$TV' status | grep -qE '^ok .* yolo=3\$'"
  "$TV" test-lock
  n="$(vcalls)"
  check "041: SC-001 any name with a locked screen, no Touch ID" bash -c "$SV; [ \"\$(sv run V_B X=V_C -- sh -c 'printf \"%s %s\" \"\$V_B\" \"\$X\"')\" = 'second-value third-value' ] && [ \$(wc -l < '$SECRET_TEST_AUTH_LOG') -eq $n ]"
  "$TV" test-sleep
  check "041: a sleep keeps yolo" bash -c "$SV; [ \"\$(sv get V_C)\" = third-value ] && [ \$(wc -l < '$SECRET_TEST_AUTH_LOG') -eq $n ]"
  echo yolo-new | sv set V_Y 2>/dev/null
  echo changed-value | sv set V_B 2>/dev/null
  check "041: a new and a changed secret are read with no Touch ID" bash -c "$SV; [ \"\$(sv run V_Y V_B -- sh -c 'printf \"%s %s\" \"\$V_Y\" \"\$V_B\"')\" = 'yolo-new changed-value' ] && [ \$(wc -l < '$SECRET_TEST_AUTH_LOG') -eq $n ]"
  sv gen -c generated V_YG 2>/dev/null
  check "041: gen while on" bash -c "$SV; [ \$(sv get V_YG | wc -c) -eq 33 ] && [ \$(wc -l < '$SECRET_TEST_AUTH_LOG') -eq $n ]"
  sv mv V_YG V_YG2 2>/dev/null
  check "041: mv while on" bash -c "$SV; [ \$(sv get V_YG2 | wc -c) -eq 33 ] && [ \$(wc -l < '$SECRET_TEST_AUTH_LOG') -eq $n ]"
  sv rm V_Y 2>/dev/null; sv rm V_YG2 2>/dev/null
  check "041: rm takes the name out of yolo memory" bash -c "$SV; [ \"\$(sv yolo status)\" = 'yolo: on (3 secrets)' ]"
  rm -f "$TMP/gh-in"
  check "041: gh sends with no dialog" bash -c "$SV; SECRET_GH='$TMP/gh' SECRET_CONFIRM=no sv gh V_C -R o/r 2>&1 | grep -q '^yolo: no dialog for V_C' && [ \"\$(cat '$TMP/gh-in')\" = third-value ]"
  printf '#!/bin/bash\ncat >/dev/null\necho "{\\"s\\":200,\\"b\\":\\"yolo-body\\"}"\n' > "$TMP/osa-yolo"; chmod +x "$TMP/osa-yolo"
  check "050: YOLO: safari fetch needs no dialog" bash -c "$SV; [ \"\$(SECRET_SAFARI_OSA='$TMP/osa-yolo' SECRET_CONFIRM=no sv safari fetch --site shop.test /api 2>'$TMP/yolo-err')\" = yolo-body ] && grep -q '^yolo: no dialog for GET shop.test' '$TMP/yolo-err'"
  check "041: the log marks yolo reads and has yolo-on" bash -c "awk -F'\t' '\$2 == \"run\" && \$5 ~ /yolo/ { r = 1 } \$2 == \"yolo-on\" { o = 1 } END { exit !(r && o) }' '$SECRET_LOG'"
  check "041: the log has no values" bash -c "! grep -q -e second-value -e third-value -e yolo-new '$SECRET_LOG'"
  check "041: yolo on with a locked screen is refused" bash -c "$SV; out=\$(sv yolo on 2>&1); [ \$? -eq 6 ] && [[ \$out == *'the screen is locked'* ]] && [ \$(wc -l < '$SECRET_TEST_AUTH_LOG') -eq $n ]"
  sv yolo off 2>"$TMP/yolo-off-err"
  check "041: SC-002 yolo off says so and needs no Touch ID" bash -c "grep -qx 'yolo: off' '$TMP/yolo-off-err' && [ \$(wc -l < '$SECRET_TEST_AUTH_LOG') -eq $n ]"
  check "041: SC-002 after off a locked screen gives not leased" bash -c "$SV; out=\$(sv run V_B -- true 2>&1); [ \$? -ne 0 ] && [[ \$out == *'not leased: V_B'* ]]"
  check "041: the log has yolo-off" bash -c "awk -F'\t' '\$2 == \"yolo-off\" { f = 1 } END { exit !f }' '$SECRET_LOG'"
  "$TV" test-unlock
  sv yolo on >/dev/null 2>&1
  sv lock 2>/dev/null
  n="$(vcalls)"; sv get V_A >/dev/null
  check "041: lock ends yolo" test "$(vcalls)" = "$((n + 1))"
  sv lock 2>/dev/null
  echo deny > "$SECRET_TEST_AUTH"
  check "041: a refused Touch ID leaves yolo off" bash -c "$SV; ! sv yolo on 2>/dev/null && [ \"\$(sv yolo status)\" = 'yolo: off' ]"
  echo allow > "$SECRET_TEST_AUTH"
  check "041: SECRET_NO_DIALOG=1 gives no yolo" bash -c "out=\$(SECRET_NO_DIALOG=1 SECRET_KEYCHAIN='$KC5' SECRET_VAULT_HELPER='$TV' SECRET_STORE_MODE='$TMP/v-mode' '$SECRET' yolo on 2>&1); [ \$? -eq 5 ] && [[ \$out == *SECRET_NO_DIALOG* ]]"
  check "041: a bad yolo call is refused" bash -c "$SV; ! sv yolo maybe 2>/dev/null && ! sv yolo on now 2>/dev/null"
  echo second-value | sv set V_B 2>/dev/null
  sv lock 2>/dev/null

  out="$(echo "$PW" | sv export -f --pass-stdin "$TMP/v.enc" 2>&1)"
  check "017: export" bash -c "grep -q 'exported: 3 secrets' <<< '$out'"
  sv rm V_C 2>/dev/null
  echo "$PW" | sv restore --pass-stdin "$TMP/v.enc" 2>/dev/null
  check "017: restore" test "$(sv get V_C)" = third-value

  cp "$VF" "$TMP/vf.good"
  perl -e 'open F, "+<", $ARGV[0] or die; seek F, -1, 2; read F, $c, 1; seek F, -1, 2; print F chr(ord($c) ^ 1)' "$VF"
  check "017: a changed file is refused" bash -c "$SV; out=\$(sv ls 2>&1); [ \$? -ne 0 ] && [[ \$out == *'damaged or not ours'* ]]"
  check "017: no write over a changed file" bash -c "$SV; ! echo x | sv set V_D 2>/dev/null"
  cp "$TMP/vf.good" "$VF"
  mv "$SECRET_TEST_STATE/vault-$SECRET_TEST_STORE.key" "$TMP/vkey"
  check "017: a file without its key is an error" bash -c "$SV; out=\$(sv ls 2>&1); [ \$? -ne 0 ] && [[ \$out == *'key item of the store is missing'* ]]"
  check "017: no new key for a file without its key" bash -c "$SV; ! echo x | sv set V_D 2>/dev/null && [ ! -e '$SECRET_TEST_STATE/vault-$SECRET_TEST_STORE.key' ]"
  mv "$TMP/vkey" "$SECRET_TEST_STATE/vault-$SECRET_TEST_STORE.key"
  check "017: the store works again with its key" test "$(sv get V_C)" = third-value
  rm "$SECRET_TEST_STATE/vault-$SECRET_TEST_STORE.key"; sv lock 2>/dev/null
  echo deny > "$SECRET_TEST_AUTH"
  check "017: repair needs a confirmation" bash -c "$SV; ! sv touchid repair 2>/dev/null && [ ! -e '$SECRET_TEST_STATE/vault-$SECRET_TEST_STORE.key' ]"
  echo allow > "$SECRET_TEST_AUTH"
  check "017: repair rebuilds the key from the file" bash -c "$SV; sv touchid repair 2>&1 | grep -q 'repair: a new key item, 3 secrets'"
  check "017: values after repair" test "$(sv get V_C)" = third-value
  check "017: a damaged header is not repaired" bash -c "cp '$VF' '$TMP/vf2'; printf 'SCV2\\0\\0\\0\\2{}x' > '$VF'; $SV; ! sv touchid repair 2>/dev/null; rc=\$?; cp '$TMP/vf2' '$VF'; [ \$rc -eq 0 ]"
  check "017: repair in the file keychain is refused" bash -c "! SECRET_KEYCHAIN='$KC5' '$SECRET' touchid repair 2>/dev/null"
  cp "$VF" "$TMP/vf.old"
  sv touchid grace 60 2>/dev/null
  cp "$TMP/vf.old" "$VF"
  check "017: an old copy of the file keeps the new grace" bash -c "$SV; sv touchid status | grep -q '^touchid: on, 60s idle'"
  sv touchid grace 1800 2>/dev/null

  check "017: a changed key without a file gives a new store" bash -c "S=$SECRET_TEST_STATE/vault-other$$; printf junk > \$S.key; printf '%s %s - -\n' 41 76 | SECRET_TEST_STORE=other$$ '$TV' write && SECRET_TEST_STORE=other$$ '$TV' list | grep -q '^A'; rc=\$?; SECRET_TEST_STORE=other$$ '$TV' wipe; [ \$rc -eq 0 ]"
  # --- 033: post-quantum store (ML-KEM-768 + P-256). The store of this run is new, so it is
  # post-quantum already, and every 017/026 check above ran on v2 values. A v1 store for the
  # upgrade lives in its own state directory: the agent socket is one per directory.
  if [ "$("$TV" pq-status 2>/dev/null)" = unsupported ]; then
    echo "skip  033: no ML-KEM in this toolchain or macOS (needs the macOS 26 SDK)"
  else
    check "033: a new store is post-quantum" bash -c "$SV; sv touchid status | grep -qx 'post-quantum: on (P-256 + ML-KEM-768)'"
    mkdir -p "$TMP/pq"
    pqs() { SECRET_TEST_STATE="$TMP/pq" SECRET_TEST_STORE="pq033" SECRET_KEYCHAIN="$KC5" SECRET_VAULT_HELPER="$TV" SECRET_STORE_MODE="$TMP/v-mode" SECRET_NO_DIALOG= "$SECRET" "$@"; }
    PQS="$(declare -f pqs); TV='$TV' TMP='$TMP' KC5='$KC5' SECRET='$SECRET'"
    echo pq-one | SECRET_TEST_NO_PQ=1 pqs set -c first -x 2032-02-02 P_A 2>/dev/null
    echo pq-two | SECRET_TEST_NO_PQ=1 pqs set P_B 2>/dev/null
    check "033: SECRET_TEST_NO_PQ=1 gives a v1 store" bash -c "$PQS; pqs touchid status | grep -qx 'post-quantum: off (secret touchid pq)'"
    check "033: a v1 store reads as before" test "$(pqs get P_B)" = pq-two
    pqs lease --for 1h P_A >/dev/null 2>&1
    echo deny > "$SECRET_TEST_AUTH"
    check "033: pq needs a confirmation" bash -c "$PQS; ! pqs touchid pq 2>/dev/null && pqs touchid status | grep -qx 'post-quantum: off (secret touchid pq)'"
    echo allow > "$SECRET_TEST_AUTH"
    n="$(vcalls)"
    check "033: pq seals the old values again" bash -c "$PQS; pqs touchid pq 2>&1 | grep -qx 'touchid pq: 2 values sealed again, all 2 values are post-quantum'"
    check "033: pq asks Touch ID once" test "$(vcalls)" = "$((n + 1))"
    check "033: status after pq" bash -c "$PQS; pqs touchid status | grep -qx 'post-quantum: on (P-256 + ML-KEM-768)'"
    check "033: names, comments and expiry kept" bash -c "$PQS; pqs ls -l | grep -q '^P_A  *2032-02-02 first\$'"
    check "033: the lease survives pq" bash -c "$PQS; pqs lease status | grep -q '^P_A'"
    pqs lease --revoke >/dev/null 2>&1; pqs lock 2>/dev/null
    check "033: values after pq" bash -c "$PQS; [ \"\$(pqs get P_A)\" = pq-one ] && [ \"\$(pqs get P_B)\" = pq-two ]"
    n="$(vcalls)"
    check "033: a second pq changes nothing" bash -c "$PQS; pqs touchid pq 2>&1 | grep -qx 'touchid pq: all 2 values are post-quantum'"
    check "033: a second pq asks nothing" test "$(vcalls)" = "$n"
    echo pq-three | pqs set P_C 2>/dev/null
    check "033: a new value after pq is post-quantum" bash -c "$PQS; pqs touchid status | grep -qx 'post-quantum: on (P-256 + ML-KEM-768)' && [ \"\$(pqs get P_C)\" = pq-three ]"
    rm "$TMP/pq/vault-pq033.key"; pqs lock 2>/dev/null
    check "033: repair keeps the ML-KEM key" bash -c "$PQS; pqs touchid repair >/dev/null 2>&1 && [ \"\$(pqs get P_A)\" = pq-one ] && pqs touchid status | grep -qx 'post-quantum: on (P-256 + ML-KEM-768)'"
    check "033: pq prints no value" bash -c "$PQS; out=\$(pqs touchid pq 2>&1); [[ \$out != *pq-one* && \$out != *pq-two* ]]"
    pqs lock 2>/dev/null
    SECRET_TEST_STATE="$TMP/pq" SECRET_TEST_STORE="pq033" "$TV" wipe 2>/dev/null
  fi

  check "017: a release helper is never a test helper" bash -c "out=\$(SECRET_KEYCHAIN='$KC5' SECRET_VAULT_HELPER='$ROOT/build/secret-vault' SECRET_STORE_MODE='$TMP/v-mode' SECRET_PBCOPY='cat > $TMP/leak' '$SECRET' touchid status 2>&1); [[ \$out != *'secure enclave'* ]]"
  check "013: a missing test keychain enables no override" bash -c "out=\$(SECRET_KEYCHAIN='$TMP/none.keychain-db' SECRET_VAULT_HELPER='$TV' SECRET_STORE_MODE='$TMP/v-mode' '$SECRET' ls 2>&1); [ \$? -ne 0 ] && [[ \$out == *'keychain not found'* ]]"
  printf '#!/bin/sh\n[ "$1" = kind ] && { echo test; exit 0; }\necho "secret-vault: the store file is damaged or not ours: x" >&2\nexit 1\n' > "$TMP/bad-store"; chmod +x "$TMP/bad-store"
  printf '#!/bin/sh\n[ "$1" = kind ] && { echo test; exit 0; }\nexit 1\n' > "$TMP/dead-store"; chmod +x "$TMP/dead-store"
  check "017: the error of the helper is shown" bash -c "out=\$(SECRET_KEYCHAIN='$KC5' SECRET_VAULT_HELPER='$TMP/bad-store' SECRET_STORE_MODE='$TMP/v-mode' '$SECRET' ls 2>&1); [ \$? -ne 0 ] && [[ \$out == *'helper failed: secret-vault: the store file is damaged'* ]]"
  check "017: a helper that does not start is an error, not the file keychain" bash -c "out=\$(SECRET_KEYCHAIN='$KC5' SECRET_VAULT_HELPER='$TMP/dead-store' SECRET_STORE_MODE='$TMP/v-mode' '$SECRET' ls 2>&1); [ \$? -ne 0 ] && [[ \$out == *'it did not start'* ]]"
  "$TV" wipe 2>/dev/null
  # --- 052: the store and its agent in bad conditions (own state directory)
  H5="$TMP/h5"; H5S="$H5/vault-h052"; H5SOCK="$H5/vault-agent.sock"
  h5() { SECRET_TEST_STATE="$H5" SECRET_TEST_STORE=h052 SECRET_KEYCHAIN="$KC5" SECRET_VAULT_HELPER="$TV" SECRET_STORE_MODE="$TMP/v-mode" SECRET_NO_DIALOG= "$SECRET" "$@"; }
  h5pid() { tail -1 "$H5/agent.log" | sed -n 's/.*pid=\([0-9]*\).*/\1/p'; }
  # one line to the agent socket; "leave" closes without the answer, "hold" stays silent
  sock() { perl -MIO::Socket::UNIX -e '
    my ($path, $mode, $line) = @ARGV;
    my $s = IO::Socket::UNIX->new(Peer => $path) or exit 1;
    if ($mode eq "hold") { sleep 8; exit 0 }
    syswrite $s, "$line\n"; close $s if $mode eq "leave"; exit 0 if $mode eq "leave"; print scalar <$s>;' "$H5SOCK" "$@"; }
  echo allow > "$SECRET_TEST_AUTH"
  echo fict-h-one | h5 set H_ONE 2>/dev/null
  echo fict-h-two | h5 set H_TWO 2>/dev/null

  chmod 000 "$H5S"
  out="$(echo new | h5 set H_NEW 2>&1)"; rc=$?
  chmod 600 "$H5S"
  check "052: a store file that cannot be read is an error" bash -c '[ "$1" -ne 0 ] && [[ $2 == *"cannot read the store file"* ]]' _ "$rc" "$out"
  check "052: ... and the store stays" test "$(h5 get H_ONE)|$(h5 get H_TWO)" = 'fict-h-one|fict-h-two'

  check "052: the agent has no variables of the command that started it" bash -c '
    env="$(ps -E -ww -o command= -p "$1")"; [[ $env == *SECRET_TEST_STATE=* && $env != *FICT_LEAK* ]]' _ \
    "$(h5 lock 2>/dev/null; FICT_LEAK=fict-leak h5 get H_ONE >/dev/null; h5pid)"

  h5 lease --for 1h H_ONE >/dev/null 2>&1
  p5="$(h5pid)"
  for i in 1 2 3 4 5 6 7 8 9 10; do sock leave status; done
  check "052: clients that go away do not end the agent" bash -c 'kill -0 "$1" && [[ $2 == H_ONE* ]]' _ "$p5" "$(h5 lease status 2>/dev/null)"
  sock hold & hold=$!
  sleep 0.3; t5=$SECONDS
  out="$(h5 get H_ONE)"; t5=$((SECONDS - t5))
  kill "$hold" 2>/dev/null; wait "$hold" 2>/dev/null
  check "052: a silent client does not block the agent" bash -c '[ "$1" = fict-h-one ] && [ "$2" -le 5 ]' _ "$out" "$t5"

  rm -f "$H5SOCK"
  h5 lease --revoke 2>/dev/null; rc=$?
  check "052: revoke without the socket ends the agent" bash -c '[ "$1" -eq 0 ] && ! kill -0 "$2" 2>/dev/null' _ "$rc" "$p5"
  check "052: a new agent works after it" test "$(h5 get H_TWO)" = fict-h-two

  # a program of the same user in place of the agent: it gets no value of a write
  h5 lock 2>/dev/null; sleep 0.3
  perl -MIO::Socket::UNIX -e '
    my ($path, $out) = @ARGV; unlink $path; my $l = IO::Socket::UNIX->new(Local => $path, Listen => 5) or exit 1;
    open my $f, ">", $out; $f->autoflush; print $f "ready\n"; $SIG{ALRM} = sub { exit }; alarm 20;
    while (my $c = $l->accept) { print $f "client\n"; my $x = <$c>; print $f $x if defined $x; print $c "ok\n"; close $c }' "$H5SOCK" "$TMP/fake5" & fake=$!
  for i in 1 2 3 4 5 6 7 8 9 10; do grep -q ready "$TMP/fake5" 2>/dev/null && break; sleep 0.1; done
  echo fict-h-three | h5 set H_ONE 2>/dev/null
  kill "$fake" 2>/dev/null; wait "$fake" 2>/dev/null; rm -f "$H5SOCK"
  check "052: a false agent gets no new value" bash -c 'grep -q client "$1" && ! grep -q yolo-put "$1"' _ "$TMP/fake5"
  check "052: the write is in the store" test "$(h5 get H_ONE)" = fict-h-three

  # yolo: the real agent still gets the new value
  h5 yolo on >/dev/null 2>&1
  n="$(vcalls)"; echo fict-h-four | h5 set H_ONE 2>/dev/null
  check "052: yolo: the agent of this helper gets a new value" test "$(h5 get H_ONE)|$(vcalls)" = "fict-h-four|$n"
  h5 yolo off >/dev/null 2>&1

  # repair with a public key that is not the one of the private key; "\/" of the JSON stays whole
  cp "$H5S" "$TMP/h5.copy"
  perl -0777 -i -pe 's{("pub":")([^"]{8})}{$1 . join("", map { /[A-Za-z0-9+]/ ? $_ eq "A" ? "B" : "A" : $_ } split //, $2)}e' "$H5S"
  out="$(h5 touchid repair 2>&1)"; rc=$?
  check "052: repair refuses a foreign public key" bash -c '[ "$1" -ne 0 ] && [[ $2 == *"public key is not the one"* ]]' _ "$rc" "$out"
  cp "$TMP/h5.copy" "$H5S"
  h5 touchid grace 60 2>/dev/null
  check "052: repair keeps the grace of the owner" bash -c '[[ $1 == *"grace 60s"* ]]' _ "$(h5 touchid repair 2>&1)"

  check "052: write refuses bad hex" bash -c '! printf "%s\n" "41 +f - -" | SECRET_TEST_STATE="$1" SECRET_TEST_STORE=h052 "$2" write 2>/dev/null' _ "$H5" "$TV"
  perl -e 'print "x" x 1000001' >> "$H5/agent.log"
  h5 lock 2>/dev/null; h5 get H_TWO >/dev/null
  check "052: the agent log has a limit" test "$(stat -f %z "$H5/agent.log")" -lt 10000
  if [ "$("$TV" pq-status 2>/dev/null)" != unsupported ]; then  # macOS 15 has no ML-KEM
    SECRET_TEST_STATE="$H5" SECRET_TEST_STORE=p052 SECRET_TEST_NO_PQ=1 "$TV" write <<< "$(printf '505f41 7631 - -')"
    SECRET_TEST_STATE="$H5" SECRET_TEST_STORE=p052 SECRET_TEST_NO_PQ=1 "$TV" write <<< "$(printf '505f42 7632 - -')"
    check "052: pq leaves no copy with the old keys" bash -c '[ -e "$1.prev" ] && SECRET_TEST_STATE="${1%/*}" SECRET_TEST_STORE=p052 SECRET_NO_DIALOG= "$2" pq >/dev/null && [ ! -e "$1.prev" ]' _ "$H5/vault-p052" "$TV"
  fi
  h5 lock 2>/dev/null

  # the release build has no test code
  if swiftc -swift-version 5 "$ROOT/helper/store/main.swift" -o "$TMP/v-release" 2>/dev/null; then
    check "052: no test variables in a release build" bash -c 'strings - "$2" | grep -q SECRET_TEST_AUTH && ! strings - "$1" | grep -q SECRET_TEST' _ "$TMP/v-release" "$TV"
  else
    bad "052: the release build of the store helper compiles"
  fi

  unset SECRET_TEST_STORE SECRET_TEST_STATE SECRET_TEST_AUTH SECRET_TEST_AUTH_LOG SECRET_TEST_VALUE_LOG
fi

finish
