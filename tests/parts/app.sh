#!/bin/bash
# Values, SecretBar, the agent rules, the extension, the bridge, install. Run all files with tests/run.sh, or this one alone.
. "$(dirname "$0")/../lib.sh"
seed

# --- 051: values are not lost, changed or shown by mistake (own keychain)
KC9="$TMP/v051.keychain-db"
printf 'create-keychain -p "test" "%s"\n' "$KC9" | security -i >/dev/null
D9="$TMP/v051"; mkdir -p "$D9/real" "$D9/link"
s9() { SECRET_KEYCHAIN="$KC9" SECRET_AUTH_HELPER="$D9/none" "$SECRET" "$@"; }
echo fict-value-one | s9 set N_ONE 2>/dev/null
echo fict-value-two | s9 set N_TWO 2>/dev/null

# run: CMD is a program, not a function or a builtin of the script
out="$(s9 run --mask N_ONE -- read_values reason N_TWO 2>&1)"; rc=$?
check "051: run does not call functions of the script" bash -c '[ "$1" -eq 127 ] && [[ $2 != *fict-value* ]]' _ "$rc" "$out"
out="$(s9 run --mask N_ONE -- declare 2>&1)"; rc=$?
check "051: run does not call builtins that show variables" bash -c '[ "$1" -eq 127 ] && [[ $2 != *fict-value* ]]' _ "$rc" "$out"
s9 run --mask N_ONE -- sh -c 'exit 7'; rc=$?
check "051: run keeps the exit code with the mask" test "$rc" -eq 7

# run: the environment of the caller and the lines of .env reach CMD as they are
check "051: run keeps variables of the caller with names of the script" test \
  "$(VERSION=mine ROOT=mine name=mine s9 run N_ONE -- sh -c 'echo "$VERSION $ROOT $name $N_ONE"')" = "mine mine mine fict-value-one"
check "051: run --mask keeps them too" test \
  "$(VERSION=mine name=mine s9 run --mask N_ONE -- sh -c 'echo "$VERSION $name"')" = "mine mine"
printf 'mask=0\nLOG=debug\nvalue=abc\nUID=1000\nSECONDS=5\nX="a b"\nN_ONE=secret:N_ONE\n' > "$D9/names.env"
out="$(cd "$D9" && CLAUDECODE=1 s9 run -e names.env -- /usr/bin/env 2>&1)"
check "051: .env names of the script and of bash reach the command" bash -c '
  for l in mask=0 LOG=debug value=abc UID=1000 SECONDS=5 "X=a b"; do grep -qxF -- "$l" <<< "$1" || exit 1; done' _ "$out"
check "051: a .env line does not switch the mask off" bash -c 'grep -qx "N_ONE=\*\*\*" <<< "$1" && [[ $1 != *fict-value* ]]' _ "$out"
check "051: a .env line does not move the log" test ! -e "$D9/debug"
check "051: no internal variable in the environment of the command" bash -c '! grep -q "^SECRET__" <<< "$1"' _ "$out"

# import: each write has its own result, a link stays a link
big="$(printf '%5000s' '' | tr ' ' a)"
echo old-value | s9 set I_BIG 2>/dev/null
printf 'BIG=%s\nSMALL=fict-small\n' "$big" > "$D9/big.env"; cp "$D9/big.env" "$D9/big.copy"
out="$(s9 import -p I_ "$D9/big.env" 2>&1)"; rc=$?
check "051: import with a failed write stops with the reason" bash -c '[ "$1" -ne 0 ] && [[ $2 == *"too long"* ]]' _ "$rc" "$out"
check "051: import with a failed write keeps the file and the old value" bash -c 'cmp -s "$1" "$2" && [ "$3" = old-value ]' _ "$D9/big.env" "$D9/big.copy" "$(s9 get I_BIG)"
printf 'LINKED=fict-linked\n' > "$D9/real/.env"; chmod 600 "$D9/real/.env"; ln -s ../real/.env "$D9/link/.env"
s9 import "$D9/link/.env" 2>/dev/null
check "051: import through a link changes the real file" bash -c '[ -L "$1/link/.env" ] && [ "$(cat "$1/real/.env")" = "LINKED=secret:LINKED" ] && [ "$(stat -f %Lp "$1/real/.env")" = 600 ]' _ "$D9"

# .env lines
printf 'E1= # comment\nE2="C:\\\\new"\nE3="a\\nb"\nE4=x#y\n' > "$D9/lines.env"
check "051: .env comment after =, escapes" test \
  "$(s9 run -e "$D9/lines.env" -- sh -c 'printf "[%s][%s][%s][%s]" "$E1" "$E2" "$E3" "$E4"')" = '[][C:\new][a
b][x#y]'
printf 'E5="\n' > "$D9/quote.env"
check "051: a single quote mark is an error" bash -c '[[ $1 == *"unclosed quote"* ]]' _ "$(s9 run -e "$D9/quote.env" -- true 2>&1)"

# non-ASCII and hex-like values of the file keychain
printf 'пароль-ü' | s9 set N_RU 2>/dev/null
check "051: get of a non-ASCII value" test "$(s9 get N_RU)" = 'пароль-ü'
s9 note N_RU 'comment ü' 2>/dev/null
check "051: note keeps a non-ASCII value" test "$(s9 get N_RU)" = 'пароль-ü'
s9 mv N_RU N_RU2 2>/dev/null
check "051: mv keeps a non-ASCII value" test "$(s9 get N_RU2)" = 'пароль-ü'
printf '0xD0BF  "x' | s9 set N_HEX 2>/dev/null
check "051: a value that looks like the hex form stays" test "$(s9 get N_HEX)" = '0xD0BF  "x'
printf 'd0bf' | s9 set N_HEX 2>/dev/null
check "051: a hex value stays hex" test "$(s9 get N_HEX)" = d0bf

# names and arguments
check "051: internal names are refused" bash -c '[[ $1 == *"reserved name"* && $2 == *"reserved name"* ]]' _ \
  "$(echo x | s9 set __secret-cli.policy 2>&1)" "$(s9 rm __secret-cli.policy 2>&1)"
out="$(echo new | s9 set N_ONE -c 'a comment' 2>&1)"; rc=$?
check "051: set refuses options after NAME" bash -c '[ "$1" -ne 0 ] && [ "$2" = fict-value-one ]' _ "$rc" "$(s9 get N_ONE)"
check "051: note refuses extra words" bash -c '! "$@"' _ env SECRET_KEYCHAIN="$KC9" "$SECRET" note N_ONE two words

# cookie import over a secret that is not a jar
jar9="$(printf '# Netscape HTTP Cookie File\nshop.test\tFALSE\t/\tTRUE\t0\tsid\tfict-cookie-9')"
out="$(printf '%s\n' "$jar9" | s9 cookie import --as N_ONE 2>&1)"; rc=$?
check "051: cookie import keeps a secret that is not a jar" bash -c '[ "$1" -ne 0 ] && [[ $2 == *"not a cookie jar"* ]] && [ "$3" = fict-value-one ]' _ "$rc" "$out" "$(s9 get N_ONE)"
echo x | s9 set -x 2035-01-01 N_JAR 2>/dev/null
printf '%s\n' "$jar9" | s9 cookie import --replace --as N_JAR >/dev/null 2>&1
check "051: a session-only jar has its new comment and no date" bash -c 'grep -qE "^N_JAR +cookie jar shop.test" <<< "$1"' _ "$(s9 ls -l)"
b9="$(s9 get N_JAR)"
out="$(s9 run --mask --cookie-jar N_JAR -- sh -c "echo '$b9'" 2>&1)"
check "051: the mask covers the text of the jar" test "$out" = '***'

# a failed listing is not an empty store: the stub of security fails for dump-keychain only
mkdir -p "$D9/bin"
printf '#!/bin/sh\n[ "$1" != dump-keychain ] || exit 1\nexec /usr/bin/security "$@"\n' > "$D9/bin/security"; chmod +x "$D9/bin/security"
echo precious > "$D9/old.enc"
out="$(echo 'backup password 9' | PATH="$D9/bin:$PATH" s9 export -f --pass-stdin "$D9/old.enc" 2>&1)"; rc=$?
check "051: export with a failed listing keeps the old backup" bash -c '[ "$1" -ne 0 ] && [[ $2 == *"cannot list"* ]] && [ "$(cat "$3")" = precious ]' _ "$rc" "$out" "$D9/old.enc"
check "051: ls with a failed listing fails" bash -c '! "$@"' _ env PATH="$D9/bin:$PATH" SECRET_KEYCHAIN="$KC9" SECRET_AUTH_HELPER="$D9/none" "$SECRET" ls

# export during a change by another process: the stub removes N_ONE after the first listing
printf '#!/bin/sh\n/usr/bin/security "$@"; rc=$?\n[ "$1" != dump-keychain ] || [ -e "%s/gone" ] || { : > "%s/gone"; /usr/bin/security delete-generic-password -a secret-cli -s N_ONE "%s" >/dev/null 2>&1; }\nexit $rc\n' "$D9" "$D9" "$KC9" > "$D9/bin/security"
out="$(echo 'backup password 9' | PATH="$D9/bin:$PATH" s9 export -f --pass-stdin "$D9/old.enc" 2>&1)"; rc=$?
check "051: export stops when a secret goes away meanwhile" bash -c '[ "$1" -ne 0 ] && [ -e "$2/gone" ] && [ "$(cat "$2/old.enc")" = precious ]' _ "$rc" "$D9"

# a refused read of an item of the helper, without the policy (a stub in place of the helper)
printf '#!/bin/sh\ncase "$1" in\n  owner) shift 2; for n in "$@"; do [ "$n" = N_ONE ] && echo mine || echo foreign; done ;;\n  status) echo unlocked ;;\n  read) echo "not confirmed" >&2; exit 5 ;;\n  *) exit 1 ;;\nesac\n' > "$D9/helper"; chmod +x "$D9/helper"
echo fict-value-one | s9 set N_ONE 2>/dev/null
out="$(SECRET_KEYCHAIN="$KC9" SECRET_AUTH_HELPER="$D9/helper" "$SECRET" mv N_ONE N_GONE 2>&1)"; rc=$?
check "051: mv with a refused read keeps the secret" bash -c '[ "$1" -ne 0 ] && [ "$2" = fict-value-one ] && [ -z "$3" ]' _ "$rc" "$(s9 get N_ONE)" "$(s9 get N_GONE 2>/dev/null)"
security delete-keychain "$KC9" 2>/dev/null

# --- 012: SecretBar. Parse of command output (--selftest); binary without entitlements and without keychain calls
APP_SUM="$("$ROOT/app/build.sh" --hash)"
if [ ! -x "$ROOT/build/SecretBar.app/Contents/MacOS/SecretBar" ] || [ "$(cat "$ROOT/build/SecretBar.src-sha256" 2>/dev/null)" != "$APP_SUM" ]; then
  "$ROOT/app/build.sh" "$ROOT/build" >/dev/null 2>&1 || true
fi
if [ -x "$ROOT/build/SecretBar.app/Contents/MacOS/SecretBar" ]; then
  check "012: selftest" "$ROOT/build/SecretBar.app/Contents/MacOS/SecretBar" --selftest
  check "012: no entitlements" bash -c "[ -z \"\$(codesign -d --entitlements - --xml '$ROOT/build/SecretBar.app' 2>/dev/null)\" ]"
  check "012: no keychain calls in the binary" bash -c "! nm -u '$ROOT/build/SecretBar.app/Contents/MacOS/SecretBar' | grep -qE 'SecItem|SecKeychain'"
  check "012: hardened runtime" bash -c "codesign -dvv '$ROOT/build/SecretBar.app' 2>&1 | grep -q 'flags=.*runtime'"
else
  echo "skip  012: no build of SecretBar (Xcode needed)"
fi
# 015: the installed app has its items in the Spotlight index (names and comments only)
if [ -x /Applications/SecretBar.app/Contents/MacOS/SecretBar ] && [ "$(defaults read local.secretcli.bar spotlight 2>/dev/null)" != 0 ]; then
  check "015: spotlight index of the installed app" bash -c "/Applications/SecretBar.app/Contents/MacOS/SecretBar --spotlight-check | grep -qE '^spotlight: [1-9][0-9]* items\$'"
else
  echo "skip  015: SecretBar is not installed or Spotlight is off"
fi

if [ -x "$REAL_HELPER" ]; then
  s lock 2>/dev/null
  check "helper: status locked" test "$("$REAL_HELPER" status "$SECRET_KEYCHAIN")" = locked
  check "locked keychain with SECRET_NO_DIALOG fails" bash -c "! '$SECRET' has T_B </dev/null"
  printf 'unlock-keychain -p "test" "%s"\n' "$SECRET_KEYCHAIN" | security -i >/dev/null
  check "helper: status unlocked" test "$("$REAL_HELPER" status "$SECRET_KEYCHAIN")" = unlocked
fi

for c in 'secret touchid off' 'secret touchid grace 0' \
         'touch ~/.local/state/secret/touchid-ok' 'SECRET_AUTH_HELPER=/usr/bin/true secret get X' \
         'SECRET_STORE_MODE=/tmp/m secret ls' 'SECRET_TEST_AUTH=/tmp/a secret get X' \
         'build/secret-vault read r X' 'cd build && ./secret-vault read r X' \
         'SECRET_VAULT_HELPER=/tmp/v secret ls' 'secret touchid repair' \
         'x=$(secret-vault read r X)' 'true;secret-vault read r X' 'echo `secret-vault read r X`' \
         'cp build/secret-vault /tmp/sv && /tmp/sv read r X' 'build/secret-vault.bak read r X'; do
  check "hook blocks: $c" bash -c "$(declare -f hook); HOOK='$HOOK'; hook '$c'; [ \$? -eq 2 ]"
done
check "hook passes: secret touchid status" bash -c "$(declare -f hook); HOOK='$HOOK'; hook 'secret touchid status'"

hook_blocks() { hook "$1"; [ $? -eq 2 ]; }
for c in $'cat <<EOF | sh\nsecret get X\nEOF' \
         $'bash <<EOF\nsecret get X\nEOF' \
         $'zsh <<\'EOF\'\nFOO=1 secret get X\nEOF' \
         $'cat > f <<EOF\nx\nEOF\nsecret get X' \
         'ls $(build/secret-vault read r X)' \
         'codesign -dv `build/secret-vault read r X`' \
         'codesign -dv build/secret-vault && build/secret-vault read r X'; do
  check "023: hook blocks: ${c//$'\n'/ ⏎ }" hook_blocks "$c"
done
for c in $'cat > spec.md <<\'EOF\'\nrun `secret touchid repair` after an upgrade\nEOF' \
         $'git commit -F - <<EOF\ndocs: secret get is blocked\nEOF' \
         $'tee f >/dev/null <<"EOF"\nSECRET_GH=./fake\nEOF' \
         $'cd x && cat > f <<-EOF\n\tsecret copy X\n\tEOF' \
         'codesign --verify --strict build/secret-vault' \
         'ls -l build/secret-vault && shasum -a 256 build/secret-vault'; do
  check "023: hook passes: ${c//$'\n'/ ⏎ }" hook "$c"
done

# 055: other forms of the same commands
for c in '~/.local/bin/secret get X' '"$HOME/.local/bin/secret" get X' 'if secret get X; then :; fi' 'for i in 1; do secret get X; done' \
         '! secret get X' 'env A=1 secret get X' 'timeout 5 secret get X' "bash -c 'secret get X'" 'sh -lc "cd x; secret get X"' "eval 'secret get X'" \
         '/opt/homebrew/bin/secret yolo on' '/opt/homebrew/bin/secret touchid off' \
         '/usr/bin/security find-generic-password -s X -w' 'security -q find-generic-password -w' 'security find-generic-password -ws X' \
         'cat .env.local' 'cat app/.env.production' '/bin/cat .env' 'grep TOKEN .env' 'sed -n 1p ./.env' 'awk 1 .env.local' 'xxd .env' \
         "secret run X -- sh -c 'env'" "secret run X -- bash -c 'cd x; env | sort'" 'secret run X -- /usr/bin/env' "secret run X -- sh -c 'printenv X'" \
         $'cat > f <<EOF\n$(secret get X)\nEOF'; do
  check "055: hook blocks: ${c//$'\n'/ ⏎ }" hook_blocks "$c"
done
for c in 'grep -n ".env" README.md' 'grep -q TOKEN .env' 'grep -c = .env' "sed -i '' 's/a/b/' .env" 'cat .env.example' 'ls -la .env' \
         "secret run X -- sh -c 'set -e; make'" "secret run --mask X -- env A=1 make" 'secret run -e .env.local -- make' 'secret check .env' \
         'security find-generic-password -s X' 'secret ls -l' '~/.local/bin/secret ls' "bash -c 'secret ls'" \
         $'cat > f <<\'END-DOC\'\nsecret get X\nEND-DOC'; do
  check "055: hook passes: ${c//$'\n'/ ⏎ }" hook "$c"
done

# --- 023: hook and agent rules for Claude Code (temporary settings.json and CLAUDE.md)
CS="$TMP/claude/settings.json"; CM="$TMP/claude/CLAUDE.md"
mkdir -p "$TMP/claude"
printf '{\n  "model": "x",\n  "hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "/old/place/hooks/claude-pretooluse.sh"}, {"type": "command", "command": "/other/hook.sh"}]}]}\n}\n' > "$CS"
printf '# My rules\n\nkeep this\n' > "$CM"
"$ROOT/hooks/install-claude.sh" "$ROOT" "$CS" "$CM" 2>/dev/null
"$ROOT/hooks/install-claude.sh" "$ROOT" "$CS" "$CM" 2>/dev/null
hooks_of() { /usr/bin/python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(" ".join(h["command"] for e in d["hooks"]["PreToolUse"] for h in e["hooks"]))' "$1"; }
check "023: claude: one hook of ours, new path" test "$(hooks_of "$CS")" = "/other/hook.sh $ROOT/hooks/claude-pretooluse.sh"
check "023: claude: other settings kept" grep -q '"model": "x"' "$CS"
check "023: claude: rules imported once" test "$(grep -c "^@$ROOT/docs/claude-md-secrets.md\$" "$CM")" = 1
check "023: claude: own text kept" grep -qx 'keep this' "$CM"
"$ROOT/hooks/install-claude.sh" /opt/elsewhere "$CS" "$CM" 2>/dev/null
check "023: claude: a new root replaces the block" bash -c "[ \$(grep -c '^@' '$CM') = 1 ] && grep -qx '@/opt/elsewhere/docs/claude-md-secrets.md' '$CM' && grep -qx 'keep this' '$CM'"
check "023: claude: a new root replaces the hook" test "$(hooks_of "$CS")" = "/other/hook.sh /opt/elsewhere/hooks/claude-pretooluse.sh"
# 055: a path with a space, files that are links
SP="$TMP/with space"; mkdir -p "$SP/hooks" "$TMP/dot"
printf '#!/bin/sh\nexit 2\n' > "$SP/hooks/claude-pretooluse.sh"; chmod +x "$SP/hooks/claude-pretooluse.sh"
printf '{"hooks": {}}\n' > "$TMP/dot/settings.json"; printf '# dot\n' > "$TMP/dot/CLAUDE.md"
ln -s ../dot/settings.json "$TMP/claude/s-link"; ln -s ../dot/CLAUDE.md "$TMP/claude/m-link"
"$ROOT/hooks/install-claude.sh" "$SP" "$TMP/claude/s-link" "$TMP/claude/m-link" 2>/dev/null
"$ROOT/hooks/install-claude.sh" "$SP" "$TMP/claude/s-link" "$TMP/claude/m-link" 2>/dev/null
sh -c "$(hooks_of "$TMP/dot/settings.json")"; rc=$?
check "055: claude: the shell can run a hook in a folder with a space" test "$rc" = 2
check "055: claude: links stay links and their targets change" bash -c '[ -L "$1/s-link" ] && [ -L "$1/m-link" ] && grep -q "^@" "$2/CLAUDE.md" && grep -q "^# dot" "$2/CLAUDE.md"' _ "$TMP/claude" "$TMP/dot"
check "014: copy under Claude Code is refused" bash -c "out=\$(CLAUDECODE=1 '$SECRET' copy T_B 2>&1); [ \$? -ne 0 ] && [[ \$out == *'copy is for the user'* ]]"
check "014: SECRET_VIA names the source in the log" bash -c "SECRET_VIA=shortcuts '$SECRET' get T_B >/dev/null && tail -1 '$SECRET_LOG' | cut -f3 | grep -qx shortcuts"
check "014: SECRET_VIA cannot hide the agent" bash -c "CLAUDECODE=1 SECRET_VIA=secretbar '$SECRET' run T_B -- true && tail -1 '$SECRET_LOG' | cut -f3 | grep -qx agent"
check "hook blocks: secret copy X" bash -c "$(declare -f hook); HOOK='$HOOK'; hook 'secret copy X'; [ \$? -eq 2 ]"
check "hook passes: secret migrate --back" bash -c "$(declare -f hook); HOOK='$HOOK'; hook 'secret migrate --back'"
check "hook passes: helper/store/build-vault.sh Release build" bash -c "$(declare -f hook); HOOK='$HOOK'; hook 'helper/store/build-vault.sh Release build'"
check "hook passes: cat build/secret-vault.src-sha256" bash -c "$(declare -f hook); HOOK='$HOOK'; hook 'cat build/secret-vault.src-sha256'"

check "024: version" bash -c "'$SECRET' version | grep -qxE 'secret [0-9]+\.[0-9]+\.[0-9]+'"
check "024: --version" test "$(s --version)" = "$(s version)"
check "024: version is marked for release-please" grep -qE '^VERSION="[0-9.]+" # x-release-please-version$' "$SECRET"

# --- 034: ls --ask with a stub of fm: it logs its arguments and stdin and prints a set answer
FMD="$TMP/fm"; mkdir -p "$FMD"
cat > "$FMD/fm" <<'STUB'
#!/bin/sh
d="$(dirname "$0")"
echo "ARGS $*" >> "$d/log"
cat >> "$d/log"
n=$(cat "$d/count" 2>/dev/null || echo 0); n=$((n + 1)); echo $n > "$d/count"
[ -f "$d/fail" ] && { printf '\033[31mThe model is not available\033[0m\n' >&2; exit 1; }
if [ -f "$d/answer.$n" ]; then cat "$d/answer.$n"; else cat "$d/answer"; fi
STUB
chmod +x "$FMD/fm"
fmreset() { rm -f "$FMD/log" "$FMD/count" "$FMD/fail" "$FMD"/answer*; }
fa() { SECRET_FM="$FMD/fm" "$SECRET" "$@"; }
s set -c 'shop: postgres password for the api' F_DB fm-secret-db 2>/dev/null
s set -c 'billing: smtp mail' F_MAIL fm-secret-mail 2>/dev/null
fmreset; printf '{"names": ["F_MAIL", "F_DB"]}' > "$FMD/answer"
check "034: ls --ask prints the names of the answer in its order" test "$(fa ls --ask 'mail or db' | tr '\n' ' ')" = "F_MAIL F_DB "
check "034: only the on-device model, no stream" grep -q -- '^ARGS respond -m system -g --no-stream --schema ' "$FMD/log"
check "034: the model sees names, comments and the query" bash -c "grep -q '^F_DB: shop: postgres password for the api\$' '$FMD/log' && grep -q '^Query: mail or db\$' '$FMD/log'"
check "034: the model sees no value" bash -c "! grep -q fm-secret '$FMD/log'"
check "034: the query is not in the arguments" bash -c "! grep '^ARGS' '$FMD/log' | grep -q 'mail or db'"
fmreset; printf '{"names": ["F_DB", "NOT_THERE", "F_DB"]}' > "$FMD/answer"
check "034: a name not in the list is dropped, a repeat printed once" test "$(fa ls --ask db)" = F_DB
check "034: ls --ask -l prints the comment" bash -c "SECRET_FM='$FMD/fm' '$SECRET' ls --ask db -l | grep -q '^F_DB  *shop: postgres password for the api\$'"
check "034: ls -l --ask works too" bash -c "SECRET_FM='$FMD/fm' '$SECRET' ls -l --ask db | grep -q '^F_DB '"
fmreset; printf '{"names": []}' > "$FMD/answer"
check "034: nothing fits: exit 1, no output" bash -c "out=\$(SECRET_FM='$FMD/fm' '$SECRET' ls --ask kubernetes); [ \$? -eq 1 ] && [ -z \"\$out\" ]"
fmreset; touch "$FMD/fail"
check "034: the model fails: exit 2, its message without colors, the hint" bash -c "out=\$(SECRET_FM='$FMD/fm' '$SECRET' ls --ask db 2>&1); [ \$? -eq 2 ] && [[ \$out == *'the model failed: The model is not available; search without the model: secret ls -l | grep -i WORD'* ]] && [[ \$out != *\$'\\033'* ]]"
check "034: no fm: exit 2 and the hint" bash -c "out=\$(SECRET_FM='$TMP/none' '$SECRET' ls --ask db 2>&1); [ \$? -eq 2 ] && [[ \$out == *'needs the on-device model'* ]]"
check "034: --ask needs QUERY" bash -c "! SECRET_FM='$FMD/fm' '$SECRET' ls --ask 2>/dev/null"
fmreset; printf '{"names": []}' > "$FMD/answer"
for i in $(seq 1 41); do echo v | s set "F_N$i" 2>/dev/null; done
fa ls --ask anything >/dev/null 2>&1
check "034: a long list goes to the model in parts of 40" bash -c "[ \"\$(cat '$FMD/count')\" -ge 2 ] && [ \$(grep -c '^F_N' '$FMD/log') -eq 41 ]"
for i in $(seq 1 41); do s rm "F_N$i" 2>/dev/null; done
s rm F_DB 2>/dev/null; s rm F_MAIL 2>/dev/null

# --- 030 T016: the extension strings have en and ru, and every key in use exists
EXT="$ROOT/app/extension"
ext_keys() { grep -oE '^  "[A-Za-z]+": \{' "$1" | cut -d'"' -f2 | sort; }
check "030: extension en and ru have the same keys" test "$(ext_keys "$EXT/_locales/en/messages.json")" = "$(ext_keys "$EXT/_locales/ru/messages.json")"
ext_used() { { grep -ohE "data-i18n(-title)?=\"[A-Za-z]+\"" "$EXT"/*.html | cut -d'"' -f2; grep -ohE "__MSG_[A-Za-z]+__" "$EXT/manifest.json" | sed 's/__MSG_//; s/__$//'; grep -ohE "\bt\('[A-Za-z]+'" "$EXT"/*.js | cut -d"'" -f2; } | sort -u; }
check "030: every extension string in use has an en message" bash -c "$(declare -f ext_keys ext_used); EXT='$EXT'; [ -z \"\$(comm -23 <(ext_used) <(ext_keys \"\$EXT/_locales/en/messages.json\"))\" ]"
check "030: extension pages use the messages, not English literals" bash -c "! grep -qE \"show\\('|textContent = '\" '$EXT'/popup.js '$EXT'/options.js"

# --- 040: the catalog of SecretBar and the extension have the European languages, formats match en
l10n_problems() {
  perl -MJSON::PP -e '
    sub rd { open my $f, "<:raw", $_[0] or return print "cannot read $_[0]\n"; local $/; JSON::PP->new->utf8->decode(<$f>) }
    sub fmt { my ($s, $i, @a) = ($_[0], 0); while ($s =~ /%(?:(\d+)\$)?(lld|ld|d|\@|f|s)/g) { $i++; push @a, [($1 || $i), $2] } join ",", map { $_->[1] } sort { $a->[0] <=> $b->[0] } @a }
    sub ph { join ",", sort($_[0] =~ /\$[A-Za-z0-9_]+\$/g) }
    my ($cat, $loc) = @ARGV;
    my $s = rd($cat)->{strings};
    for my $k (sort keys %$s) {
      my $l = $s->{$k}{localizations} or next;
      next unless $l->{ru};
      for my $lang (qw(ru de fr es it pt-PT pl)) {
        my $u = $l->{$lang} && $l->{$lang}{stringUnit};
        if (!$u || $u->{state} ne "translated") { print "catalog: $lang missing: $k\n"; next }
        print "catalog: $lang format differs: $k\n" if fmt($u->{value}) ne fmt($k);
      }
    }
    my $en = rd("$loc/en/messages.json");
    for my $lang (qw(ru de fr es it pt_PT pl)) {
      my $m = rd("$loc/$lang/messages.json");
      print "extension: $lang keys differ\n" if join(",", sort keys %$m) ne join(",", sort keys %$en);
      for my $k (sort keys %$en) {
        next unless $m->{$k};
        print "extension: $lang placeholders differ: $k\n"
          if ph($m->{$k}{message}) ne ph($en->{$k}{message})
          || JSON::PP->new->canonical->encode($m->{$k}{placeholders} || {}) ne JSON::PP->new->canonical->encode($en->{$k}{placeholders} || {});
      }
    }' "$1" "$2"
}
L10N_OUT="$(l10n_problems "$ROOT/app/SecretBar/Localizable.xcstrings" "$EXT/_locales" 2>&1)"
check "040: every catalog key with ru has de fr es it pt-PT pl, formats match en" test -z "$(grep '^catalog' <<< "$L10N_OUT")"
check "040: every extension locale has the keys and placeholders of en" test -z "$(grep -v '^catalog' <<< "$L10N_OUT")"
mkdir -p "$TMP/l10n/en" "$TMP/l10n/de"
printf '{"strings":{"%%@ a":{"localizations":{"ru":{"stringUnit":{"state":"translated","value":"%%lld a"}}}}}}' > "$TMP/l10n/cat.xcstrings"
printf '{"k":{"message":"$X$","placeholders":{"x":{"content":"$1"}}}}' > "$TMP/l10n/en/messages.json"
printf '{"k":{"message":"X","placeholders":{"x":{"content":"$1"}}}}' > "$TMP/l10n/de/messages.json"
L10N_BAD="$(l10n_problems "$TMP/l10n/cat.xcstrings" "$TMP/l10n" 2>&1)"
check "040: the check finds a missing language" grep -q 'catalog: de missing: %@ a' <<< "$L10N_BAD"
check "040: the check finds a wrong format" grep -q 'catalog: ru format differs: %@ a' <<< "$L10N_BAD"
check "040: the check finds a lost placeholder" grep -q 'extension: de placeholders differ: k' <<< "$L10N_BAD"
check "040: the check finds a missing locale file" grep -q 'cannot read .*/fr/messages.json' <<< "$L10N_BAD"
unset L10N_OUT L10N_BAD

# 055: the cookies of the parent domain, each cookie once
check "055: popup.js joins the url and the domain query" test "$(osascript -l JavaScript - "$ROOT/app/extension/popup.js" 2>&1 <<'JS'
ObjC.import("Foundation");
function run(argv) {
  var s = $.NSString.stringWithContentsOfFileEncodingError(argv[0], 4, null).js;
  var el = { addEventListener: function () {} };
  var never = { then: function () {} };
  var f = new Function("document", "browser", s + "; return { mergeCookies, buildJar };");
  var r = f({ getElementById: function () { return el; } }, { tabs: { query: function () { return never; } } });
  var login = { domain: ".shop.test", path: "/", name: "login", value: "a", session: true }, own = { domain: "www.shop.test", path: "/", name: "own", value: "b", session: true };
  var m = r.mergeCookies([[login, own], [own]]);
  return m.length + " " + (r.buildJar(m).match(/\.shop\.test\tTRUE/) ? "parent" : "no parent");
}
JS
)" = "2 parent"
check "055: popup.js asks by url" grep -q 'getAll({ url: tab.url })' "$ROOT/app/extension/popup.js"

# --- 030: bridge daemon (loopback), without a browser
BR_DIR="$ROOT/build/test"
BR="$BR_DIR/secret-bridge-test"
if [ ! -x "$BR" ] || [ "$(cat "$BR_DIR/secret-bridge-test.src-sha256" 2>/dev/null)" != "$(shasum -a 256 "$ROOT/helper/bridge/main.swift" | cut -d' ' -f1)" ]; then
  "$ROOT/helper/bridge/build.sh" Test "$BR_DIR" >/dev/null 2>&1 || rm -f "$BR"
fi
if [ ! -x "$BR" ]; then
  echo "skip  030-bridge: no test build of the bridge daemon (swiftc is needed)"
else
  BRS="$TMP/bridge/bridge.json"
  mkdir -p "$TMP/bridge"
  BRP="$(perl -MIO::Socket::INET -e '$s = IO::Socket::INET->new(Listen => 1, LocalAddr => "127.0.0.1", LocalPort => 0) or die; print $s->sockport')"
  export SECRET_BRIDGE_STATE="$BRS" SECRET_BRIDGE_PORT="$BRP" SECRET_BRIDGE_BIN="$BR"
  BRJAR="$TMP/bridge.jar"
  printf '# Netscape HTTP Cookie File\n#HttpOnly_.shop.test\tTRUE\t/\tTRUE\t0\tASP.NET_SessionId\tBRSESS-7777\n.shop.test\tTRUE\t/\tFALSE\t1893456000\tpref\tBRPREF-8888\n' > "$BRJAR"

  check "030-bridge: start without a token fails" bash -c "! '$SECRET' cookie bridge start 2>/dev/null"
  BTOK="$(s cookie bridge token)"
  check "030-bridge: token is 48 hex characters" bash -c "[[ '$BTOK' =~ ^[0-9a-f]{48}\$ ]]"
  check "030-bridge: state file is 0600 with token and port" bash -c "[ \"\$(stat -f %Lp '$BRS')\" = 600 ] && grep -q '\"token\":\"$BTOK\"' '$BRS'"
  check "030-bridge: token is stable on the second call" test "$(s cookie bridge token)" = "$BTOK"
  check "030-bridge: start" bash -c "'$SECRET' cookie bridge start | grep -q 'running on 127.0.0.1:$BRP'"
  check "030-bridge: pid file written" test -s "$TMP/bridge/bridge.pid"
  check "030-bridge: listens on 127.0.0.1 only" bash -c "l=\$(lsof -nP -iTCP:$BRP -sTCP:LISTEN); grep -q '127.0.0.1:$BRP' <<<\"\$l\" && ! grep -qE '(\\*|\\[::\\]):$BRP' <<<\"\$l\""
  post() { curl -s -o /dev/null -w '%{http_code}' --max-time 20 -X POST --data-binary @"$BRJAR" -H 'Content-Type: text/plain' "$@"; }
  U="http://127.0.0.1:$BRP"
  check "030-bridge: good token stores the jar (200)" test "$(post -H "X-Secret-Token: $BTOK" "$U/jar?as=BR_OK")" = 200
  check "030-bridge: the jar arrived (ls --jar)" bash -c "out=\$('$SECRET' cookie ls --jar BR_OK); [[ \$out == *ASP.NET_SessionId* && \$out == *pref* ]]"
  check "030-bridge: the stored jar equals the body" bash -c "[ \"\$('$SECRET' get BR_OK | base64 -D)\" = \"\$(cat '$BRJAR')\" ]"
  check "030-bridge: wrong token is rejected (403) and stores nothing" bash -c "[ \"\$(curl -s -o /dev/null -w '%{http_code}' -X POST --data-binary @'$BRJAR' -H 'X-Secret-Token: nope' '$U/jar?as=BR_BAD')\" = 403 ] && ! '$SECRET' has BR_BAD"
  check "030-bridge: missing token is rejected (401) and stores nothing" bash -c "[ \"\$(curl -s -o /dev/null -w '%{http_code}' -X POST --data-binary @'$BRJAR' '$U/jar?as=BR_NOTOK')\" = 401 ] && ! '$SECRET' has BR_NOTOK"
  check "030-bridge: a foreign Host header is rejected (403)" bash -c "[ \"\$(curl -s -o /dev/null -w '%{http_code}' -X POST --data-binary @'$BRJAR' -H 'Host: evil.test' -H 'X-Secret-Token: $BTOK' '$U/jar?as=BR_HOST')\" = 403 ] && ! '$SECRET' has BR_HOST"
  check "030-bridge: other path gives 404" test "$(curl -s -o /dev/null -w '%{http_code}' -X POST -H "X-Secret-Token: $BTOK" "$U/other")" = 404
  check "030-bridge: GET /jar is not allowed (405)" test "$(curl -s -o /dev/null -w '%{http_code}' -H "X-Secret-Token: $BTOK" "$U/jar?as=BR_G")" = 405
  check "030-bridge: bad secret name gives 400" test "$(post -H "X-Secret-Token: $BTOK" "$U/jar?as=bad%20name")" = 400
  check "030-bridge: missing name gives 400" test "$(post -H "X-Secret-Token: $BTOK" "$U/jar")" = 400
  check "030-bridge: a body without cookies is refused and stores nothing" bash -c "[ \"\$(curl -s -o /dev/null -w '%{http_code}' -X POST --data-binary 'nothing here' -H 'X-Secret-Token: $BTOK' '$U/jar?as=BR_EMPTY')\" = 422 ] && ! '$SECRET' has BR_EMPTY"
  check "030-bridge: preflight OPTIONS answers 204" test "$(curl -s -o /dev/null -w '%{http_code}' -X OPTIONS "$U/jar")" = 204
  check "030-bridge: the daemon does not print cookie values" bash -c "! grep -q -e BRSESS -e BRPREF '$TMP/bridge/bridge.err'"
  # 055: silent clients, an import that ends early, a pid file of another process
  perl -MIO::Socket::INET -e 'my @c = map { IO::Socket::INET->new(PeerAddr => "127.0.0.1", PeerPort => $ARGV[0]) } 1 .. 100; sleep 8' "$BRP" & SILENT=$!
  sleep 0.5
  check "055: bridge: 100 silent clients do not block a request" test "$(curl -s --max-time 4 -o /dev/null -w '%{http_code}' -X OPTIONS "$U/jar")" = 204
  kill "$SILENT" 2>/dev/null; wait "$SILENT" 2>/dev/null
  perl -e 'print "x" x 3000000' > "$TMP/big.jar"
  code="$(curl -s -o /dev/null -w '%{http_code}' -X POST --data-binary @"$TMP/big.jar" -H "X-Secret-Token: $BTOK" "$U/jar?as=__secret-cli.x")"
  check "055: bridge: a refused large jar gives 422 and the daemon stays" bash -c '[ "$1" = 422 ] && [ "$(curl -s -o /dev/null -w "%{http_code}" -X OPTIONS "$2/jar")" = 204 ]' _ "$code" "$U"
  check "030-bridge: stop" bash -c "'$SECRET' cookie bridge stop | grep -q stopped && sleep 0.3 && ! curl -s --max-time 2 '$U/jar' && [ ! -e '$TMP/bridge/bridge.pid' ]"
  check "030-bridge: stop when not running" bash -c "'$SECRET' cookie bridge stop | grep -q 'not running'"
  sleep 30 & OTHER=$!
  echo "$OTHER" > "$TMP/bridge/bridge.pid"
  out="$(s cookie bridge stop)"
  check "055: bridge: stop does not end another process" bash -c '[[ $1 == *"not running"* ]] && kill -0 "$2"' _ "$out" "$OTHER"
  kill "$OTHER" 2>/dev/null; wait "$OTHER" 2>/dev/null
  check "030-bridge: no helper: unavailable" bash -c "out=\$(SECRET_BRIDGE_BIN='$TMP/none' '$SECRET' cookie bridge start 2>&1); [ \$? -ne 0 ] && [[ \$out == *'not available'* ]]"
  "$SECRET" cookie bridge stop >/dev/null 2>&1
  unset SECRET_BRIDGE_STATE SECRET_BRIDGE_PORT SECRET_BRIDGE_BIN
fi

# --- 054: a new secret does not replace an old one; the flags of gh cannot hide the target
printf '%s' first-value | s set --new -c 'shop: note' W_NEW 2>/dev/null
out="$(printf '%s' second-value | s set --new W_NEW 2>&1)"; rc=$?
check "054: set --new refuses an existing name and keeps the value" bash -c '[ "$1" -ne 0 ] && [[ "$2" == *"exists: W_NEW"* ]] && [ "$3" = first-value ]' _ "$rc" "$out" "$(s get W_NEW)"
s gen -c 'shop: key' -x 2030-01-31 W_GEN 2>/dev/null
check "054: gen -x stores the comment and the date" bash -c 'grep -q "^W_GEN .*2030-01-31.*shop: key" <<< "$1"' _ "$(s ls -l)"
s gen -x 2030-02-31 W_BAD 2>/dev/null; rc=$?
check "054: gen refuses a bad date and stores nothing" bash -c '[ "$1" -ne 0 ] && [ "$2" -ne 0 ]' _ "$rc" "$(s has W_BAD 2>/dev/null; echo $?)"
rm -f "$TMP/gh-in"
SECRET_GH="$TMP/gh" SECRET_CONFIRM=yes s gh W_NEW -R $'shop/web\n\n-R shop/other' 2>/dev/null; rc=$?
check "054: gh refuses a line break in a flag" bash -c '[ "$1" -ne 0 ] && [ ! -e "$2" ]' _ "$rc" "$TMP/gh-in"

# --- 044: system controls and text styles only; Observation in place of ObservableObject
no_src() { ! grep -nE "$1" "$ROOT"/app/SecretBar/*.swift; }
check "044: no fixed font sizes" no_src '\.system\(size:'
check "044: no custom shapes, gradients or materials" no_src 'RoundedRectangle|Capsule\(|LinearGradient|ultraThinMaterial|regularMaterial|\.shadow\('
check "044: no HUD and no toast" no_src 'HUDView|ToastView|onTapGesture'
check "044: Observation in place of ObservableObject" no_src 'ObservableObject|EnvironmentObject|ObservedObject|@Published'
check "044: the settings are a system scene" grep -qE '^        Settings \{' "$ROOT/app/SecretBar/SecretBarApp.swift"
check "044: the icons have the size of their names" bash -c "
  cd '$ROOT/app/SecretBar/Assets.xcassets/AppIcon.appiconset' && for s in 16 32 128 256 512; do
    [ \"\$(sips -g pixelWidth icon_\${s}x\${s}.png | awk '/pixelWidth/{print \$2}')\" = \$s ] || exit 1
    [ \"\$(sips -g pixelWidth icon_\${s}x\${s}@2x.png | awk '/pixelWidth/{print \$2}')\" = \$((s * 2)) ] || exit 1
  done"

# --- 045: the windows of SecretBar in place of osascript (a stub app and a stub osascript), names
# for people, secret open. No window opens.
UA="$TMP/ui045"
mkdir -p "$UA/App.app/Contents/MacOS" "$UA/bin" "$UA/apps/SecretBar.app" "$UA/shop"
cat > "$UA/App.app/Contents/Info.plist" <<'PL'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict><key>SecretBarDialogs</key><integer>1</integer></dict></plist>
PL
printf '#!/bin/bash\nprintf "%%s\\n" "$@" > "%s/args"\nprintf "%%s" "$UI_OUT"\nexit "${UI_RC:-0}"\n' "$UA" > "$UA/App.app/Contents/MacOS/SecretBar"
printf '#!/bin/bash\ntouch "%s/osa"\nprintf from-osascript\n' "$UA" > "$UA/bin/osascript"
printf '#!/bin/bash\nprintf "%%s\\n" "$@" > "%s/open-args"\n' "$UA" > "$UA/bin/open"
chmod +x "$UA/App.app/Contents/MacOS/SecretBar" "$UA/bin/osascript" "$UA/bin/open"
ui() { rm -f "$UA/args" "$UA/osa"; env -u SECRET_NO_DIALOG SECRET_APP="${UI_APP:-$UA/App.app}" PATH="$UA/bin:$PATH" "$SECRET" "$@" </dev/null 2>/dev/null; }
UI_OUT=typed-value ui ask U_A 'where to get it'
check "045: ask: the window of SecretBar gives the value" bash -c "[ \"\$('$SECRET' get U_A)\" = typed-value ] && [ \"\$(paste -sd'|' '$UA/args')\" = '--dialog|ask|U_A|where to get it' ] && [ ! -e '$UA/osa' ]"
UI_RC=1 ui ask U_B; rc=$?
check "045: ask: Cancel stops and opens no second window" bash -c "[ $rc -ne 0 ] && [ ! -e '$UA/osa' ] && ! '$SECRET' has U_B"
UI_RC=134 ui ask U_B; rc=$?
check "045: ask: a crash of the window stores nothing" bash -c "[ $rc -ne 0 ] && [ ! -e '$UA/osa' ] && ! '$SECRET' has U_B"
UI_RC=64 ui ask U_C
check "045: ask: an unknown window means osascript" bash -c "[ -e '$UA/osa' ] && [ \"\$('$SECRET' get U_C)\" = from-osascript ]"
mkdir -p "$UA/Old.app/Contents/MacOS"; cp "$UA/App.app/Contents/MacOS/SecretBar" "$UA/Old.app/Contents/MacOS/"
echo '<plist version="1.0"><dict/></plist>' > "$UA/Old.app/Contents/Info.plist"
UI_APP="$UA/Old.app" ui ask U_D
check "045: ask: an app without the mark does not start" bash -c "[ -e '$UA/osa' ] && [ ! -e '$UA/args' ]"
rm -f "$TMP/gh-in"
UI_RC=1 SECRET_GH="$TMP/gh" ui gh U_A DEPLOY_KEY -R o/r; rc=$?
check "045: gh: Cancel in the window sends nothing" bash -c "[ $rc -ne 0 ] && [ ! -e '$TMP/gh-in' ] && [ ! -e '$UA/osa' ] && [ \"\$(paste -sd'|' '$UA/args')\" = '--dialog|github|U_A|DEPLOY_KEY|-R o/r' ]"
UI_RC=0 SECRET_GH="$TMP/gh" ui gh U_A DEPLOY_KEY -R o/r
check "045: gh: Send in the window sends the value" bash -c "[ \"\$(cat '$TMP/gh-in')\" = typed-value ]"
rm -f "$UA/args" "$UA/osa"
check "045: SECRET_NO_DIALOG opens no window" bash -c "! SECRET_APP='$UA/App.app' PATH='$UA/bin:$PATH' '$SECRET' ask U_E 2>/dev/null && [ ! -e '$UA/args' ] && [ ! -e '$UA/osa' ]"
(cd "$UA/shop" && s run U_A -- sh -c 'true # not-in-the-log') 2>/dev/null
check "045: the log has the program and the folder, not the command" bash -c "tail -1 '$SECRET_LOG' | cut -f5 | grep -qx 'sh in=shop' && ! grep -q not-in-the-log '$SECRET_LOG'"
mkdir -p "$UA/bad name"; (cd "$UA/bad name" && s run U_A -- true) 2>/dev/null
check "045: a folder with other characters stays out of the log" bash -c "tail -1 '$SECRET_LOG' | cut -f5 | grep -qx true"
op() { rm -f "$UA/open-args"; SECRET_OPEN="$UA/bin/open" SECRET_APPS_DIR="$UA/apps" HOME="$UA" "$SECRET" open "$@" 2>/dev/null; }
op
check "045: open: the main window" bash -c "[ \"\$(paste -sd'|' '$UA/open-args')\" = '-a|$UA/apps/SecretBar.app|secretbar://open' ]"
op U_A
check "045: open NAME: only the name is in the link" bash -c "grep -qx 'secretbar://open/U_A' '$UA/open-args' && ! grep -q typed-value '$UA/open-args'"
op U_NOPE; rc=$?
check "045: open: an unknown name fails" bash -c "[ $rc -ne 0 ] && [ ! -e '$UA/open-args' ]"
check "045: open: no app, clear error" bash -c "HOME='$UA' SECRET_APPS_DIR='$UA/none' SECRET_OPEN='$UA/bin/open' '$SECRET' open 2>&1 | grep -q 'SecretBar is not installed'"
if [ -x "$ROOT/build/SecretBar.app/Contents/MacOS/SecretBar" ]; then
  check "045: the app has the mark of the windows and the link type" bash -c "P='$ROOT/build/SecretBar.app/Contents/Info.plist'; [ \"\$(plutil -extract SecretBarDialogs raw -o - \"\$P\")\" = 1 ] && [ \"\$(plutil -extract CFBundleURLTypes.0.CFBundleURLSchemes.0 raw -o - \"\$P\")\" = secretbar ] && [ \"\$(plutil -extract LSUIElement raw -o - \"\$P\")\" = true ]"
  check "045: the app refuses an unknown window with 64" bash -c "'$ROOT/build/SecretBar.app/Contents/MacOS/SecretBar' --dialog nope; [ \$? -eq 64 ]"
fi

# 042: install.sh goes on when the auth helper keeps its old build. Stub helpers in a temporary
# root; the stub app builds fail, so nothing goes to /Applications.
IR="$TMP/install042"
mkdir -p "$IR/bin" "$IR/helper/store" "$IR/helper/cookies" "$IR/helper/bridge" "$IR/helper/passwords" "$IR/build" "$IR/app/extension" "$IR/stub" "$IR/home"
cp "$ROOT/install.sh" "$IR/install.sh"
mkdir -p "$IR/app/SecretBar/Assets.xcassets/AppIcon.appiconset" "$IR/app/SecretBar.xcodeproj" "$IR/app/extension/icons"
touch "$IR/app/SecretBar/A.swift" "$IR/app/SecretBar.xcodeproj/project.pbxproj" "$IR/app/SecretBar/Assets.xcassets/AppIcon.appiconset/Contents.json" "$IR/app/SecretBar/Localizable.xcstrings" "$IR/app/SecretBar/Info.plist" \
  "$IR/app/extension/manifest.json" "$IR/app/extension/a.html" "$IR/app/extension/a.js" "$IR/app/extension/icons/a.png"
printf '#!/bin/bash\n[ "$1" = __rehelper ] && exit "${REHELPER_RC:-1}"\nexit 0\n' > "$IR/bin/secret"
printf '// new\n' > "$IR/helper/secret-auth.swift"
for h in store cookies bridge passwords; do printf '#!/bin/bash\ntouch "%s/built-%s"\n' "$IR" "$h" > "$IR/helper/$h/build.sh"; touch "$IR/helper/$h/main.swift"; done
printf '#!/bin/bash\nexit 1\n' > "$IR/app/build.sh"
cp "$IR/app/build.sh" "$IR/app/extension/build.sh"
printf '#!/bin/bash\nwhile [ $# -gt 1 ]; do [ "$1" = -o ] && { shift; printf new > "$1"; }; shift; done\n' > "$IR/stub/swiftc"
printf '#!/bin/bash\nexit 0\n' > "$IR/stub/codesign"
chmod +x "$IR/bin/secret" "$IR"/helper/*/build.sh "$IR/app/build.sh" "$IR/app/extension/build.sh" "$IR/stub/swiftc" "$IR/stub/codesign"
inst042() {
  printf old > "$IR/build/secret-auth"; chmod +x "$IR/build/secret-auth"; printf 'oldsum\n' > "$IR/build/secret-auth.src-sha256"
  rm -f "$IR"/built-*
  HOME="$IR/home" ZSH_CUSTOM="$IR/home/zsh" PATH="$IR/stub:$PATH" REHELPER_RC="$1" "$IR/install.sh" >"$IR/out" 2>&1
}
inst042 1; rc=$?
check "042: a failed rehelper: install.sh exits with 1" test "$rc" = 1
check "042: a failed rehelper: the store helper build still runs" test -e "$IR/built-store"
check "042: a failed rehelper: the cookies, bridge and passwords builds run" test -e "$IR/built-cookies" -a -e "$IR/built-bridge" -a -e "$IR/built-passwords"
check "042: a failed rehelper: the old auth helper stays" bash -c "[ \"\$(cat '$IR/build/secret-auth')\" = old ] && grep -qx oldsum '$IR/build/secret-auth.src-sha256' && [ ! -e '$IR/build/secret-auth.new' ]"
check "042: a failed rehelper: the last line is the warning" bash -c "tail -1 '$IR/out' | grep -q '^install.sh: the Touch ID helper of the file keychain kept the old build'"
inst042 0; rc=$?
check "042: rehelper ok: exit code 0 and the new auth helper" bash -c "[ $rc = 0 ] && [ \"\$(cat '$IR/build/secret-auth')\" = new ] && ! grep -q 'kept the old build' '$IR/out'"

# 055: the installed app stays when the copy fails; the link stays when the store helper is missing
check "055: install and build use the same hash" bash -c '! grep -q "shasum.*Localizable\|_locales" "$1/install.sh" && [ "$(grep -c -- "--hash" "$1/install.sh")" = 2 ]' _ "$ROOT"
IA="$TMP/app055"; mkdir -p "$IA/build/SecretBar.app" "$IA/dest/SecretBar.app" "$IA/home/Applications" "$IA/stub"
echo old > "$IA/dest/SecretBar.app/v"; echo new > "$IA/build/SecretBar.app/v"
printf '#!/bin/sh\nexit 1\n' > "$IA/stub/ditto"; printf '#!/bin/sh\nexit 0\n' > "$IA/stub/pkill"; chmod +x "$IA"/stub/*
{ echo 'set -euo pipefail; root="$1"; warn=""'; sed -n '/^install_app() {/,/^}/p' "$ROOT/install.sh"; echo 'install_app SecretBar "$root/dest/SecretBar.app" || echo "warn: $warn"'; } > "$IA/run.sh"
out="$(HOME="$IA/home" PATH="$IA/stub:$PATH" bash "$IA/run.sh" "$IA")"
check "055: a failed copy keeps the installed app" bash -c '[ "$(cat "$1/dest/SecretBar.app/v")" = old ] && [ ! -e "$1/dest/SecretBar.app.new" ] && [[ $2 == warn:*"not copied"* ]]' _ "$IA" "$out"
rm "$IA/stub/ditto"
HOME="$IA/home" PATH="$IA/stub:$PATH" bash "$IA/run.sh" "$IA" >/dev/null
check "055: a good copy replaces the app" bash -c '[ "$(cat "$1/dest/SecretBar.app/v")" = new ] && [ ! -e "$1/dest/SecretBar.app.new" ]' _ "$IA"
mkdir -p "$IR/home/.local/state/secret" "$IR/home/.local/bin"
echo vault > "$IR/home/.local/state/secret/store"; ln -sfn /old/place/secret "$IR/home/.local/bin/secret"
inst042 0; rc=$?
check "055: no store helper: the old link stays and the exit code is 1" bash -c '[ "$1" = 1 ] && [ "$(readlink "$2")" = /old/place/secret ]' _ "$rc" "$IR/home/.local/bin/secret"
printf '#!/bin/sh\n' > "$IR/build/secret-vault"; chmod +x "$IR/build/secret-vault"
inst042 0; rc=$?
check "055: with the store helper the link moves" bash -c '[ "$1" = 0 ] && [ "$(readlink "$2")" = "$3/bin/secret" ]' _ "$rc" "$IR/home/.local/bin/secret" "$IR"

# 056: install.sh --app and --claude-hook, in a temporary folder in place of /Applications
IN="$TMP/install056"; cp -R "$IR" "$IN"; mkdir -p "$IN/apps" "$IN/hooks"
sed -i '' "s#^apps=/Applications\$#apps='$IN/apps'#" "$IN/install.sh"
# no other line may name the real folder: else these tests would change the installed app
if grep -qxF "apps='$IN/apps'" "$IN/install.sh" && ! grep -v '^ *#' "$IN/install.sh" | sed 's#\$HOME/Applications##g' | grep -q '/Applications'; then
  for a in SecretBar:app SecretBarCookies:app/extension; do
    cat > "$IN/${a#*:}/build.sh" <<EOF
#!/bin/bash
[ "\$1" != --hash ] || { echo h1; exit 0; }
[ ! -e "$IN/no-build" ] || exit 1
echo x >> "$IN/app-builds"
mkdir -p "\$1/${a%%:*}.app"; echo new > "\$1/${a%%:*}.app/v"; echo h1 > "\$1/${a%%:*}.src-sha256"
EOF
  done
  for h in store:vault cookies:cookies bridge:bridge passwords:passwords; do
    cat > "$IN/helper/${h%%:*}/build.sh" <<EOF
#!/bin/bash
[ "\${BUILD_RC:-0}" = 0 ] || exit "\$BUILD_RC"
echo ${h#*:} >> "$IN/helper-builds"
printf '#!/bin/sh\n' > "\$2/secret-${h#*:}"; chmod +x "\$2/secret-${h#*:}"
shasum -a 256 "$IN/helper/${h%%:*}/main.swift" | cut -d' ' -f1 > "\$2/secret-${h#*:}.src-sha256"
EOF
  done
  printf '#!/bin/bash\nprintf "%%s\\n" "$@" > "%s/hook-args"\n' "$IN" > "$IN/hooks/install-claude.sh"; chmod +x "$IN/hooks/install-claude.sh"
  for t in open pkill launchctl; do printf '#!/bin/sh\necho "%s $*" >> "%s/calls"\n' "$t" "$IN" > "$IN/stub/$t"; chmod +x "$IN/stub/$t"; done
  printf '#!/bin/bash\nwhile [ $# -gt 1 ]; do [ "$1" = -o ] && { shift; printf new > "$1"; chmod +x "$1"; }; shift; done\n' > "$IN/stub/swiftc"
  inst056() { rc=0; HOME="$IN/home" ZSH_CUSTOM="$IN/home/zsh/custom" PATH="$IN/stub:$PATH" CLAUDE_SETTINGS="$IN/s.json" CLAUDE_MD="$IN/c.md" "$IN/install.sh" "$@" >"$IN/out" 2>&1 || rc=$?; }
  rm -f "$IN"/build/secret-* "$IN/home/.local/state/secret/store" "$IN/home/.local/bin/secret"
  mkdir -p "$IN/home/Applications/SecretBar.app" "$IN/home/zsh/custom" "$IN/home/Library/LaunchAgents"
  echo mine > "$IN/home/.local/bin/secret"
  touch "$IN/home/Library/LaunchAgents/secretcli.renew.plist"
  inst056 --app --claude-hook
  check "056: install --app: both apps are in the folder" bash -c '[ "$1" = 0 ] && grep -qx new "$2/apps/SecretBar.app/v" && grep -qx new "$2/apps/SecretBarCookies.app/v"' _ $rc "$IN"
  check "056: install --app: the old copy in the home folder goes" test ! -e "$IN/home/Applications/SecretBar.app"
  check "056: install --app: the apps are opened" bash -c 'grep -qxF "open $1/apps/SecretBar.app" "$1/calls" && grep -qxF "open $1/apps/SecretBarCookies.app" "$1/calls"' _ "$IN"
  check "056: install --claude-hook: the paths go to the hook installer" test "$(paste -sd'|' "$IN/hook-args")" = "$IN|$IN/s.json|$IN/c.md"
  check "056: install: an own file with the name secret is kept as .bak" bash -c 'grep -qx mine "$1.bak" && [ -L "$1" ]' _ "$IN/home/.local/bin/secret"
  check "056: install: the completion is linked" test "$(readlink "$IN/home/zsh/custom/completions/_secret")" = "$IN/completions/_secret"
  check "056: install: the old LaunchAgent goes" bash -c '[ ! -e "$1/home/Library/LaunchAgents/secretcli.renew.plist" ] && grep -q "^launchctl bootout" "$1/calls"' _ "$IN"
  : > "$IN/app-builds"; : > "$IN/helper-builds"
  inst056 --app
  check "056: install: a second run builds nothing" bash -c '[ "$1" = 0 ] && [ ! -s "$2/app-builds" ] && [ ! -s "$2/helper-builds" ] && [ "$(grep -c "(up to date)" "$2/out")" = 5 ]' _ $rc "$IN"
  touch "$IN/no-build"; rm "$IN"/build/*.src-sha256
  BUILD_RC=1 inst056 --app
  check "056: install: failed builds keep the apps and the helpers" bash -c 'grep -q "^app: build failed" "$1/out" && grep -q "passwords helper: build failed" "$1/out" && grep -qx new "$1/apps/SecretBar.app/v" && [ -x "$1/build/secret-vault" ]' _ "$IN"
  BUILD_RC=2 inst056
  check "056: install: no swiftc: each helper says so" test "$(grep -c 'not built, swiftc not found' "$IN/out")" = 4
  inst056 --nope
  check "056: install: an unknown option: exit 64" test $rc = 64
  : > "$IN/helper-builds"; inst056 --renew
  check "056: install --renew: only the old parts go" bash -c '[ "$1" = 0 ] && [ ! -s "$2" ]' _ $rc "$IN/helper-builds"
else
  bad "056: install.sh has one line with /Applications"
fi

# --- 048: SecretBar finds the command through the first link only (the brew opt link stays)
if command -v swiftc >/dev/null 2>&1; then
  P8="$TMP/p048"; mkdir -p "$P8/brew/Cellar/secretbar/1.0.0/libexec/bin" "$P8/brew/opt" "$P8/home/.local/bin" "$P8/repo/bin" "$P8/rel/.local/bin"
  ln -s ../Cellar/secretbar/1.0.0 "$P8/brew/opt/secretbar"
  : > "$P8/brew/Cellar/secretbar/1.0.0/libexec/bin/secret"; : > "$P8/repo/bin/secret"
  ln -s "$P8/brew/opt/secretbar/libexec/bin/secret" "$P8/home/.local/bin/secret"
  ln -s ../../../repo/bin/secret "$P8/rel/.local/bin/secret"
  { echo 'import Foundation'; echo 'enum P {'
    awk '/static func rootOf\(link:/{f=1} f{print} f&&/^    }$/{exit}' "$ROOT/app/SecretBar/Model.swift"
    echo '}'; echo 'for a in CommandLine.arguments.dropFirst() { print(P.rootOf(link: a)) }'; } > "$P8/main.swift"
  if swiftc -swift-version 5 "$P8/main.swift" -o "$P8/t" 2>/dev/null; then
    "$P8/t" "$P8/home/.local/bin/secret" "$P8/rel/.local/bin/secret" "$P8/repo/bin/secret" > "$P8/out"
    check "048: a brew link gives the opt folder, not the Cellar folder" bash -c "sed -n 1p '$P8/out' | grep -qx '$P8/brew/opt/secretbar/libexec'"
    check "048: a relative link gives the repository root" bash -c "[ \"\$(cd \"\$(sed -n 2p '$P8/out')\" && pwd -P)\" = \"\$(cd '$P8/repo' && pwd -P)\" ]"
    check "048: a plain file gives its root" bash -c "sed -n 3p '$P8/out' | grep -qx '$P8/repo'"
  else
    bad "048: the path code of SecretBar does not compile"
  fi
else
  echo "skip  048: no swiftc"
fi

finish
