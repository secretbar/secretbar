#!/bin/bash
# The command with the file keychain, the hook, Touch ID of the file keychain. Run all files with tests/run.sh, or this one alone.
. "$(dirname "$0")/../lib.sh"

printf '%s' "$TRICKY" | s set T_A 2>/dev/null
check "set from stdin keeps special characters" test "$(s get T_A)" = "$TRICKY"
check "set with VALUE argument" s set T_B second
check "has: existing" s has T_A
check "has: missing" bash -c "! '$SECRET' has T_NOPE"
check "ls lists names" bash -c "'$SECRET' ls | grep -qx T_A"
echo new | s set T_A 2>/dev/null
check "set updates the value" test "$(s get T_A)" = new
check "bad name rejected" bash -c "! echo v | '$SECRET' set 'bad name'"
check "empty value rejected" bash -c "! printf '' | '$SECRET' set T_E"
check "multi-line value rejected" bash -c "! printf 'a\nb' | '$SECRET' set T_M"

echo v | s set -c 'Пароль базы, «main»' T_C 2>/dev/null
check "set -c stores a non-ASCII comment" test "$(s note T_C)" = 'Пароль базы, «main»'
echo v2 | s set T_C 2>/dev/null
check "set without -c keeps the comment" test "$(s note T_C)" = 'Пароль базы, «main»'
s note T_C 'plain comment' 2>/dev/null
check "note changes the comment" test "$(s note T_C)" = 'plain comment'
check "note keeps the value" test "$(s get T_C)" = v2
check "ls -l shows the comment" bash -c "'$SECRET' ls -l | grep -q 'T_C *plain comment'"

check "run NAME" test "$(s run T_B -- sh -c 'printf %s "$T_B"')" = second
check "run VAR=NAME" test "$(s run X=T_B -- sh -c 'printf %s "$X"')" = second
check "run with missing secret fails" bash -c "! '$SECRET' run T_NOPE -- true"

cd "$TMP" || exit 1
cat > .env <<'EOF'
# comment
export API_TOKEN="tok \"quoted\" here"
DB_PASS='single # not comment'
PLAIN=abc   # inline comment
EMPTY=
PORT=8080
EOF
s import -k -p IMP_ .env 2>/dev/null
check "import -k does not change the file" grep -q '^PORT=8080$' .env
check "import -k stores values" test "$(s get IMP_DB_PASS)" = 'single # not comment'
s import -p IMP_ .env 2>/dev/null
check "import rewrites values to references" grep -q '^export API_TOKEN=secret:IMP_API_TOKEN$' .env
check "import keeps comments and empty values" bash -c "grep -q '^# comment$' .env && grep -q '^EMPTY=$' .env"
check "import parses double quotes" test "$(s get IMP_API_TOKEN)" = 'tok "quoted" here'
check "import strips inline comments" test "$(s get IMP_PLAIN)" = abc
check "check: all references ok" s check .env
echo old | s set -c 'kept comment' -x 2033-03-03 IMP_KEEP 2>/dev/null
printf 'KEEP=new-value\n' > keep.env
s import -p IMP_ keep.env 2>/dev/null
check "import: new value for an existing item" test "$(s get IMP_KEEP)" = new-value
check "import: comment and date of an existing item kept" bash -c "'$SECRET' ls -l | grep -q '^IMP_KEEP  *2033-03-03 kept comment\$'"
check "run reads ./.env" test "$(s run -- sh -c 'printf "%s|%s|%s" "$API_TOKEN" "$DB_PASS" "$PORT"')" = 'tok "quoted" here|single # not comment|8080'
printf 'X=secret:IMP_PORT\nY=lit\n' > other.env
check "run -e FILE with SPEC" test "$(s run -e other.env Z=T_B -- sh -c 'printf "%s %s %s" "$X" "$Y" "$Z"')" = '8080 lit second'
printf 'A=secret:T_NOPE\n' > bad.env
check "check: missing reference fails" bash -c "! '$SECRET' check bad.env"
check "run: missing reference fails" bash -c "! '$SECRET' run -e bad.env -- true"
check "check prints no values" bash -c "! '$SECRET' check .env | grep -q quoted"
# --- 013: selective import and errors without the line text
printf 'SEL_A=alpha-value\nSEL_B=beta-value\nSEL_PORT=8080\nSEL_DUP=second\n' > sel.env
s import -p SEL_ --keys SEL_A,SEL_B --ref SEL_DUP=T_B sel.env 2>/dev/null
check "013: --keys stores only these keys" bash -c "'$SECRET' has SEL_SEL_A && '$SECRET' has SEL_SEL_B && ! '$SECRET' has SEL_SEL_PORT"
check "013: --keys rewrites only these lines" bash -c "grep -qx 'SEL_A=secret:SEL_SEL_A' sel.env && grep -qx 'SEL_PORT=8080' sel.env"
check "013: --ref points to an existing secret" grep -qx 'SEL_DUP=secret:T_B' sel.env
check "013: --ref stores nothing" bash -c "! '$SECRET' has SEL_SEL_DUP"
printf 'ONLY_REF=second\nOTHER_KEY=plain-other\n' > onlyref.env
s import --ref ONLY_REF=T_B onlyref.env 2>/dev/null
check "013: --ref without --keys moves no other key" bash -c "grep -qx 'OTHER_KEY=plain-other' onlyref.env && grep -qx 'ONLY_REF=secret:T_B' onlyref.env && ! '$SECRET' has OTHER_KEY"
printf 'X_ONE=1\n' > miss.env
check "013: a missing key changes nothing" bash -c "! '$SECRET' import --keys X_TWO miss.env 2>/dev/null && grep -qx 'X_ONE=1' miss.env"
printf 'GOOD=1\nsupersecretline\n' > bad1.env
check "013: bad line error hides the text" bash -c "out=\$('$SECRET' check bad1.env 2>&1); [[ \$out == *'bad line 2'* ]] && [[ \$out != *supersecretline* ]]"
printf '9c2VjcmV0LXZhbHVl=\n' > bad2.env
check "013: bad name error hides the text" bash -c "out=\$('$SECRET' check bad2.env 2>&1); [[ \$out == *'bad env var name in line 1'* ]] && [[ \$out != *c2VjcmV0* ]]"

s rm T_A 2>/dev/null
check "rm deletes" bash -c "! '$SECRET' has T_A"
check "rm missing fails" bash -c "! '$SECRET' rm T_A"

check "ask without a dialog fails" bash -c "! '$SECRET' ask T_X </dev/null"
check "missing keychain fails" env SECRET_KEYCHAIN="$TMP/none.keychain-db" bash -c "! '$SECRET' ls"

# --- 001: gen
s gen G_A 2>/dev/null
check "gen: default 32 alnum" bash -c "v=\$('$SECRET' get G_A); [ \${#v} -eq 32 ] && [[ \$v =~ ^[A-Za-z0-9]+\$ ]]"
s gen -l 24 -s hex G_H 2>/dev/null
check "gen: hex of length 24" bash -c "[[ \$('$SECRET' get G_H) =~ ^[0-9a-f]{24}\$ ]]"
s gen -s symbols G_S 2>/dev/null
check "gen: symbols has a symbol and no unsafe characters" bash -c "v=\$('$SECRET' get G_S); [[ \$v == *[^A-Za-z0-9]* ]] && [[ \$v =~ ^[A-Za-z0-9!#%+.=@^_~-]+\$ ]]"
old="$(s get G_A)"
check "gen: refuses an existing name" bash -c "! '$SECRET' gen G_A"
check "gen: existing value kept" test "$(s get G_A)" = "$old"
s gen -f -c 'generated' G_A 2>/dev/null
check "gen -f replaces the value" bash -c "[ \"\$('$SECRET' get G_A)\" != '$old' ]"
check "gen -c sets the comment" test "$(s note G_A)" = generated
check "gen: output has no value" bash -c "out=\$('$SECRET' gen -f G_A 2>&1); v=\$('$SECRET' get G_A); [[ \$out != *\$v* ]] && [[ \$out == 'generated: G_A (32 chars)' ]]"
check "gen: bad length rejected" bash -c "! '$SECRET' gen -l 4 G_X"

# --- 001: run --mask
printf '%s' 'mask-me-1' | s set M_A 2>/dev/null
printf '%s' 'mask-me-1-longer' | s set M_B 2>/dev/null
check "mask: stdout" test "$(s run --mask M_A -- sh -c 'echo "x $M_A y"')" = 'x *** y'
check "mask: stderr" test "$(s run --mask M_A -- sh -c 'echo "e $M_A" >&2' 2>&1 >/dev/null)" = 'e ***'
check "mask: exit code kept" bash -c "'$SECRET' run --mask M_A -- sh -c 'exit 7'; [ \$? -eq 7 ]"
check "mask: longer value first" test "$(s run --mask M_A M_B -- sh -c 'echo "$M_B"')" = '***'
check "mask: SECRET_RUN_MASK=1" test "$(SECRET_RUN_MASK=1 s run M_A -- sh -c 'echo "$M_A"')" = '***'
check "run without mask unchanged" test "$(s run M_A -- sh -c 'echo "$M_A"')" = mask-me-1
printf 'P=secret:M_A\nPORT=8080\n' > mask.env
check "mask: plain .env values not masked" test "$(s run --mask -e mask.env -- sh -c 'echo "$P $PORT"')" = '*** 8080'
check "mask: stdin passes to the command" test "$(echo in | s run --mask M_A -- cat)" = in

# --- 001: log
: > "$SECRET_LOG"
s get M_A >/dev/null
s run M_A M_B -- true
CLAUDECODE=1 s get M_B >/dev/null
check "log: get and run written" test "$(wc -l < "$SECRET_LOG" | tr -d ' ')" = 3
check "log: run line has names and command" bash -c "grep -qE \$'\\trun\\thuman\\tM_A M_B\\ttrue( in=[A-Za-z0-9._-]+)?\$' '$SECRET_LOG'"
check "log: CLAUDECODE marks agent" bash -c "tail -1 '$SECRET_LOG' | grep -q \$'\\tget\\tagent\\tM_B'"
check "log: no values in the file" bash -c "! grep -q mask-me '$SECRET_LOG'"
check "log: file mode 600" test "$(stat -f %Lp "$SECRET_LOG")" = 600
check "log NAME filters" test "$(s log M_B | wc -l | tr -d ' ')" = 2
check "log -n" test "$(s log -n 1 | wc -l | tr -d ' ')" = 1
SECRET_LOG=off s get M_A >/dev/null
check "SECRET_LOG=off writes nothing" test "$(wc -l < "$SECRET_LOG" | tr -d ' ')" = 3

# --- 001: Claude Code hook
HOOK="$ROOT/hooks/claude-pretooluse.sh"
hook() { perl -MJSON::PP -e 'print encode_json({tool_name => "Bash", tool_input => {command => $ARGV[0]}})' "$1" | "$HOOK" 2>/dev/null; }
for c in 'secret get GITHUB_TOKEN' \
         'security find-generic-password -a secret-cli -s X -w ~/Library/Keychains/secrets.keychain-db' \
         'security find-generic-password -g -s X' \
         'security dump-keychain -d login.keychain' \
         'cd proj && cat .env' \
         'secret run -e .env -- env' \
         'secret run X -- printenv X' \
         'secret run X -- set' \
         'FOO=1 secret get X' \
         'v=$(secret get X)' \
         'true && secret get X' \
         'sudo security find-generic-password -s X -w' \
         'SECRET_CONFIRM=yes secret gh X -R o/r' \
         'SECRET_GH=./fake secret gh X' \
         'secret yolo on' \
         'cd x && secret yolo on' \
         'build/SecretBar.app/Contents/MacOS/SecretBar --dialog ask X' \
         'SECRET_APP=./fake secret ask X'; do
  check "hook blocks: $c" bash -c "$(declare -f hook); HOOK='$HOOK'; hook '$c'; [ \$? -eq 2 ]"
done
for c in 'secret run --mask X -- psql' \
         'secret ls -l' \
         'secret gh X -R o/r' \
         'security find-generic-password -a secret-cli -s X' \
         'cat .env.example' \
         'secret run X -- env FOO=1 make' \
         'echo "use secret get with care"' \
         'git commit -m "docs: block secret get in the hook"' \
         'grep -n "cat .env" README.md' \
         'secret lease --for 6h SHOP_API_KEY SHOP_DB_PASSWORD' \
         'secret lease -e .env' \
         'secret lease status' \
         'secret lease --revoke' \
         'secret yolo off' \
         'secret yolo status' \
         'secret open X'; do
  check "hook passes: $c" bash -c "$(declare -f hook); HOOK='$HOOK'; hook '$c'"
done
check "026: lease needs the secure enclave store" bash -c "out=\$('$SECRET' lease T_B 2>&1); [ \$? -eq 1 ] && [[ \$out == *'lease needs the secure enclave store'* ]]"
check "026: lease status and --revoke need the secure enclave store" bash -c "! '$SECRET' lease status 2>/dev/null && ! '$SECRET' lease --revoke 2>/dev/null"
check "041: yolo needs the secure enclave store" bash -c "out=\$('$SECRET' yolo status 2>&1); [ \$? -eq 1 ] && [[ \$out == *'yolo needs the secure enclave store'* ]] && ! '$SECRET' yolo on 2>/dev/null && ! '$SECRET' yolo off 2>/dev/null"
check "hook passes input without a command" bash -c "echo '{}' | '$HOOK'"
# --- 002: copy (the clipboard is replaced by a file)
export SECRET_PBCOPY="cat > '$TMP/clip'" SECRET_PBPASTE="cat '$TMP/clip'"
printf '%s' 'clip-value-1' | s set C_A 2>/dev/null
out="$(s copy C_A 1 2>&1)"
check "copy: value in the clipboard" test "$(cat "$TMP/clip")" = clip-value-1
check "copy: output has no value" test "$out" = 'copied: C_A (clears in 1s)'
sleep 2
check "copy: clipboard cleared" test "$(cat "$TMP/clip")" = ''
s copy C_A 1 2>/dev/null
printf 'other text' > "$TMP/clip"
sleep 2
check "copy: other text kept" test "$(cat "$TMP/clip")" = 'other text'
check "copy: logged" bash -c "tail -1 '$SECRET_LOG' | grep -q \$'\\tcopy\\thuman\\tC_A'"
check "copy: bad seconds rejected" bash -c "! '$SECRET' copy C_A 0"

# --- 021: gh (gh is replaced by a script, the confirmation window is an answer from a variable)
cat > "$TMP/gh" <<EOF
#!/bin/bash
printf '%s\n' "\$*" > '$TMP/gh-args'
cat > '$TMP/gh-in'
EOF
chmod +x "$TMP/gh"
printf '%s' 'gh-value-1' | s set G_A 2>/dev/null
out="$(SECRET_GH="$TMP/gh" SECRET_CONFIRM=yes s gh G_A DEPLOY_KEY -R o/r -e prod 2>&1)"
check "021: gh: value on stdin of gh" test "$(cat "$TMP/gh-in")" = gh-value-1
check "021: gh: GH_NAME and flags to gh" test "$(cat "$TMP/gh-args")" = 'secret set DEPLOY_KEY -R o/r -e prod'
check "021: gh: output has no value" test "$out" = 'sent: G_A -> DEPLOY_KEY (-R o/r -e prod)'
check "021: gh: logged" bash -c "tail -1 '$SECRET_LOG' | grep -q \$'\\tgh\\thuman\\tG_A\\tDEPLOY_KEY (-R o/r -e prod)'"
SECRET_GH="$TMP/gh" SECRET_CONFIRM=yes s gh G_A -R o/r 2>/dev/null
check "021: gh: GH_NAME defaults to NAME" test "$(cat "$TMP/gh-args")" = 'secret set G_A -R o/r'
rm -f "$TMP/gh-in"
check "021: gh: no confirm, no push" bash -c "! SECRET_GH='$TMP/gh' SECRET_CONFIRM=no '$SECRET' gh G_A -R o/r 2>/dev/null && [ ! -e '$TMP/gh-in' ]"
check "021: gh: SECRET_NO_DIALOG, no push" bash -c "! SECRET_GH='$TMP/gh' '$SECRET' gh G_A -R o/r 2>/dev/null && [ ! -e '$TMP/gh-in' ]"
check "021: gh: --body rejected" bash -c "! SECRET_GH='$TMP/gh' SECRET_CONFIRM=yes '$SECRET' gh G_A -R o/r --body x 2>/dev/null && [ ! -e '$TMP/gh-in' ]"
check "021: gh: -f rejected" bash -c "! SECRET_GH='$TMP/gh' SECRET_CONFIRM=yes '$SECRET' gh G_A -f x.env 2>/dev/null"
check "021: gh: bad GH_NAME rejected" bash -c "! SECRET_GH='$TMP/gh' SECRET_CONFIRM=yes '$SECRET' gh G_A bad.name 2>/dev/null"
check "021: gh: missing NAME" bash -c "! SECRET_GH='$TMP/gh' SECRET_CONFIRM=yes '$SECRET' gh G_NOPE 2>/dev/null"
check "021: gh: no gh, clear error" bash -c "SECRET_GH='$TMP/no-gh' SECRET_CONFIRM=yes '$SECRET' gh G_A 2>&1 | grep -q 'gh not found'"

# 057: short flags in one word, the repository of the folder
cat > "$TMP/gh57" <<EOF
#!/bin/bash
if [ "\$1" = repo ]; then [ -z "\${GH57_NONE:-}" ] || exit 1; echo "\${GH57_URL:-https://github.com/shop/web}"; exit; fi
printf '%s\n' "\$*" > '$TMP/gh-args'
cat > '$TMP/gh-in'
EOF
chmod +x "$TMP/gh57"
gh57() { rm -f "$TMP/gh-args" "$TMP/gh-in"; SECRET_GH="$TMP/gh57" SECRET_CONFIRM=yes s gh "$@" 2>&1; }
for a in -bfake -ffake.env -ubfake -uffake.env; do
  out="$(gh57 G_A -R o/r "$a")"; rc=$?
  check "057: gh: $a rejected, its text is not shown" bash -c '[ "$1" != 0 ] && [[ "$2" != *fake* ]] && [ ! -e "$3" ]' _ "$rc" "$out" "$TMP/gh-in"
done
out="$(gh57 G_A -e prod)"
check "057: gh: no -R: the repository of the folder is shown" test "$out" = 'sent: G_A -> G_A (-e prod -R shop/web)'
check "057: gh: no -R: gh gets the same repository" test "$(cat "$TMP/gh-args")" = 'secret set G_A -e prod -R shop/web'
check "057: gh: no -R: the value arrives" test "$(cat "$TMP/gh-in")" = gh-value-1
GH_REPO=shop/other gh57 G_A >/dev/null
check "057: gh: GH_REPO goes first" test "$(cat "$TMP/gh-args")" = 'secret set G_A -R shop/other'
GH57_URL=https://git.shop.test/shop/web gh57 G_A >/dev/null
check "057: gh: another host stays in the name" test "$(cat "$TMP/gh-args")" = 'secret set G_A -R git.shop.test/shop/web'
gh57 G_A -e -R >/dev/null
check "057: gh: the value of a flag is not a target" test "$(cat "$TMP/gh-args")" = 'secret set G_A -e -R -R shop/web'
for a in '-o shop' '-oshop' '--org=shop' '-u' '--repo=o/r'; do
  # shellcheck disable=SC2086
  gh57 G_A $a >/dev/null
  check "057: gh: $a is a target" test "$(cat "$TMP/gh-args")" = "secret set G_A $a"
done
out="$(GH57_NONE=1 gh57 G_A)"; rc=$?
check "057: gh: no repository: an error, no push" bash -c '[ "$1" != 0 ] && [[ "$2" == *"add -R OWNER/REPO"* ]] && [ ! -e "$3" ]' _ "$rc" "$out" "$TMP/gh-in"

# --- 057: small defects
check "057: gen: a length with a zero in front" bash -c '"$1" gen -l 032 Z_LEN 2>/dev/null && [ "$("$1" get Z_LEN | tr -d "\n" | wc -c)" -eq 32 ]' _ "$SECRET"
check "057: gen: 09 is a number, not an error of bash" test "$(s gen -l 09 Z_LEN9 2>&1)" = 'generated: Z_LEN9 (9 chars)'
check "057: log: -n needs a number" bash -c '[[ "$("$1" log -n 2>&1)" == "secret: -n needs a number of lines" && "$("$1" log -n x 2>&1)" == "secret: -n needs"* ]]' _ "$SECRET"
mkdir -p "$TMP/dbin"
printf '#!/bin/bash\n[ "$*" != +%%Y-%%m-%%d ] || { echo 2027-03-29; exit; }\nexec /bin/date "$@"\n' > "$TMP/dbin/date"
chmod +x "$TMP/dbin/date"
echo v | s set -x 2027-03-28 Z_DST 2>/dev/null
out="$(TZ=Europe/Berlin PATH="$TMP/dbin:$PATH" s run Z_DST -- true 2>&1)"
check "057: expired yesterday, and that day had 23 hours" test "$out" = 'secret: warning: Z_DST expired on 2027-03-28'

# a masked run: signals, stdin, programs
"$SECRET" run --mask T_B -- sh -c 'echo $$ > "$1"; echo up; exec sleep 30' _ "$TMP/r57.pid" > "$TMP/r57.out" 2>&1 &
p=$!
for _ in $(seq 100); do [ ! -s "$TMP/r57.pid" ] || break; sleep 0.05; done
kill -TERM "$p"; wait "$p" 2>/dev/null; rc=$?
check "057: run --mask: SIGTERM ends with 143" test "$rc" = 143
check "057: run --mask: SIGTERM reaches the command" bash -c '[ -s "$1" ] && ! kill -0 "$(cat "$1")" 2>/dev/null' _ "$TMP/r57.pid"
check "057: run --mask: nothing else in the output" test "$(cat "$TMP/r57.out")" = up
"$SECRET" run --mask T_B -- perl -e '$SIG{TERM} = sub { print "got $ENV{T_B}\n"; exit 7 }; open F, ">", $ARGV[0]; print F $$; close F; sleep 1 for 1..30' "$TMP/r57b.pid" > "$TMP/r57.out" 2>&1 &
p=$!
for _ in $(seq 100); do [ ! -s "$TMP/r57b.pid" ] || break; sleep 0.05; done
kill -TERM "$p"; wait "$p" 2>/dev/null; rc=$?
check "057: run --mask: the last output of the command is masked, its code stays" test "$rc $(cat "$TMP/r57.out")" = '7 got ***'
out="$(s run --mask T_B -- perl -e '$| = 1; print "a"; kill INT => $$; sleep 2; print "b"' 2>/dev/null)"; rc=$?
check "057: run --mask: Ctrl-C works in the command" test "$rc $out" = '130 a'
check "057: run --mask: stdin goes to the command" test "$(printf 'in-57' | s run --mask T_B -- cat)" = in-57
# shellcheck disable=SC2016
printf 'echo "$1 $T_B"\n' > "$TMP/noshebang"; chmod +x "$TMP/noshebang"
check "057: run --mask: a script without #!" test "$(s run --mask T_B -- "$TMP/noshebang" x 2>&1)" = 'x ***'
s run --mask T_B -- "$TMP/none57" >/dev/null 2>&1; rc=$?
check "057: run --mask: no such command: 127" test "$rc" = 127
check "057: run --mask: no variable of the script stays" bash -c '! "$1" run --mask T_B -- env | grep -q SECRET__' _ "$SECRET"

# --- 046: passwords (the helper is a script; the code of macOS is an answer from a variable)
cat > "$TMP/pwh" <<EOF2
#!/bin/bash
printf '%s\n' "\$*" > '$TMP/pw-args'
cat > '$TMP/pw-in'
mode="\$1"; shift
cmd=""; carg=()
while [ \$# -gt 0 ]; do case "\$1" in --code-command) cmd="\$2" ;; --code-arg) carg+=("\$2") ;; esac; shift 2; done
code="\$("\$cmd" "\${carg[@]}" "\$mode" \$(cut -f1 '$TMP/pw-in'))" || { echo "secret-passwords: cancelled: no code" >&2; exit 4; }
[ "\$code" = 123456 ] || { echo "secret-passwords: pairing failed" >&2; exit 5; }
while IFS=\$'\t' read -r n s u h; do
  case "\$mode" in
    push) printf '%s\t%s\n' "\$n" "\${PW_FAKE_PUSH:-created}" ;;
    status) printf '%s\t%s\n' "\$n" "\${PW_FAKE_STATUS:-in sync}" ;;
    pull) printf '%s\ttaken\t%s\n' "\$n" "\$(printf '%s' pulled-value-9 | xxd -p)" ;;
  esac
done < '$TMP/pw-in'
EOF2
chmod +x "$TMP/pwh"
export SECRET_PASSWORDS_LINKS="$TMP/pw-links"
PWE="SECRET_PASSWORDS_HELPER='$TMP/pwh' SECRET_PASSWORDS_CODE=123456"
pw() { SECRET_PASSWORDS_HELPER="$TMP/pwh" SECRET_PASSWORDS_CODE=123456 "$SECRET" passwords "$@"; }
printf '%s' 'pw-value-1' | s set P_A 2>/dev/null
printf '%s' 'pw-value-2' | s set P_B 2>/dev/null
check "046: push without a link needs --site and --user" bash -c "out=\$($PWE '$SECRET' passwords push P_A 2>&1); [ \$? -ne 0 ] && [[ \$out == *'no link for P_A'* ]] && [ ! -e '$TMP/pw-in' ]"
check "046: --title is rejected with the reason" bash -c "$PWE '$SECRET' passwords push P_A --site a.example.com --user u --title T 2>&1 | grep -q 'protocol has no title'"
check "046: --site without --user is rejected" bash -c "! $PWE '$SECRET' passwords push P_A --site a.example.com 2>/dev/null"
check "046: --site with two names is rejected" bash -c "! $PWE '$SECRET' passwords push P_A P_B --site a.example.com --user u 2>/dev/null"
check "046: a user with a tab is rejected" bash -c "! $PWE '$SECRET' passwords push P_A --site a.example.com --user \$'a\tb' 2>/dev/null"
check "046: a site with a space is rejected" bash -c "! $PWE '$SECRET' passwords push P_A --site 'a b.example.com' --user u 2>/dev/null"
check "046: a missing secret: error, no helper call" bash -c "out=\$($PWE '$SECRET' passwords push P_NOPE --site a.example.com --user u 2>&1); [ \$? -ne 0 ] && [[ \$out == *'not found: P_NOPE'* ]] && [ ! -e '$TMP/pw-in' ]"
check "046: no helper: clear error" bash -c "SECRET_PASSWORDS_HELPER='$TMP/none' '$SECRET' passwords push P_A --site a.example.com --user u 2>&1 | grep -q 'helper is not built'"
out="$(pw push P_A --site 'https://Shop.Example.com:8443/login?x=1' --user admin@shop.test 2>&1)"; rc=$?
check "046: push: exit 0 and the result" test "$rc:$out" = '0:created: P_A -> admin@shop.test@shop.example.com'
check "046: push: the value is not in the helper argv" bash -c "! grep -q pw-value-1 '$TMP/pw-args'"
check "046: push: the value is hex on stdin, the site is the host" test "$(cut -f1-3 "$TMP/pw-in")|$(cut -f4 "$TMP/pw-in" | xxd -r -p)" = "P_A	shop.example.com	admin@shop.test|pw-value-1"
check "046: push: the helper gets the extension and the code command" bash -c "grep -q -- '^push --extension $ROOT/helper/passwords/extension --code-command .*/bin/secret --code-arg __passwords-code\$' '$TMP/pw-args'"
check "046: push: the link is kept" bash -c "'$SECRET' passwords ls | grep -q '^P_A  *shop.example.com  admin@shop.test\$'"
check "046: push: the log has the name and the target, no value" bash -c "tail -1 '$SECRET_LOG' | grep -q \$'\\tpasswords-push\\thuman\\tP_A\\tadmin@shop.test@shop.example.com' && ! grep -q pw-value-1 '$SECRET_LOG'"
check "046: links file mode 600" test "$(stat -f %Lp "$TMP/pw-links")" = 600
pw push P_B --site billing.example.com --user ops 2>/dev/null
rm -f "$TMP/pw-in"
check "046: push NAME uses the link" bash -c "$PWE '$SECRET' passwords push P_A 2>/dev/null && cut -f1-3 '$TMP/pw-in' | grep -qx \$'P_A\\tshop.example.com\\tadmin@shop.test'"
check "046: push --all sends all links" bash -c "PW_FAKE_PUSH=unchanged $PWE '$SECRET' passwords push --all 2>/dev/null && [ \"\$(cut -f1 '$TMP/pw-in' | sort | tr '\\n' ' ')\" = 'P_A P_B ' ]"
check "046: push: not stored is an error" bash -c "! PW_FAKE_PUSH='not stored' $PWE '$SECRET' passwords push P_A 2>/dev/null"
out="$(pw status 2>&1)"; rc=$?
check "046: status: all links, in sync, exit 0" bash -c "[ $rc = 0 ] && grep -q '^P_A  *in sync  *admin@shop.test@shop.example.com\$' <<< '$out' && grep -q '^P_B  *in sync' <<< '$out'"
check "046: status: no value in the output" bash -c "! grep -q 'pw-value' <<< '$out'"
check "046: status: differs gives exit 1" bash -c "out=\$(PW_FAKE_STATUS=differs $PWE '$SECRET' passwords status P_B 2>&1); [ \$? = 1 ] && grep -q '^P_B  *differs' <<< \"\$out\""
check "046: status: logged" bash -c "tail -1 '$SECRET_LOG' | grep -q \$'\\tpasswords-status\\thuman\\tP_B\\tops@billing.example.com'"
check "046: no code (SECRET_NO_DIALOG): error, no result" bash -c "out=\$(SECRET_PASSWORDS_HELPER='$TMP/pwh' '$SECRET' passwords push P_A 2>&1); rc=\$?; [ \$rc = 4 ] && [[ \$out == *'needs a dialog'* ]] && [[ \$out != *'created'* ]]"
check "046: a wrong code: pairing failed" bash -c "out=\$(SECRET_PASSWORDS_HELPER='$TMP/pwh' SECRET_PASSWORDS_CODE=000000 '$SECRET' passwords push P_A 2>&1); [ \$? = 5 ] && [[ \$out == *'pairing failed'* ]]"
out="$(pw pull P_PULL --site pull.example.com --user puller 2>&1)"; rc=$?
check "046: pull: stores the value" test "$rc|$(s get P_PULL)" = '0|pulled-value-9'
check "046: pull: the output has no value" test "$out" = 'taken: puller@pull.example.com -> P_PULL'
check "046: pull: takes one NAME" bash -c "! $PWE '$SECRET' passwords pull P_A P_B 2>/dev/null"
s mv P_B P_B2 2>/dev/null
check "046: mv moves the link" bash -c "'$SECRET' passwords ls | grep -q '^P_B2  *billing.example.com  ops\$' && ! '$SECRET' passwords ls | grep -q '^P_B '"
s rm P_B2 2>/dev/null
check "046: rm removes the link" bash -c "! '$SECRET' passwords ls | grep -q '^P_B2 '"
s passwords forget P_PULL 2>/dev/null
check "046: forget removes the link" bash -c "! '$SECRET' passwords ls | grep -q '^P_PULL ' && '$SECRET' has P_PULL"
check "046: forget of an unknown name fails" bash -c "! '$SECRET' passwords forget P_NOPE 2>/dev/null"
check "046: __passwords-code with SECRET_NO_DIALOG fails" bash -c "! '$SECRET' __passwords-code push P_A </dev/null 2>/dev/null"
check "046: __passwords-code gives the test code" test "$(SECRET_PASSWORDS_CODE=654321 s __passwords-code push P_A </dev/null)" = 654321
# 056: commands at the same time keep the links of the other secrets
for i in 1 2 3 4 5 6 7 8; do printf 'P_K%s\tshop.test\tkeep\n' "$i"; done > "$SECRET_PASSWORDS_LINKS"
ino="$(stat -f %i "$SECRET_PASSWORDS_LINKS")"
echo v | s set P_R0 2>/dev/null; s rm P_R0 2>/dev/null
check "056: rm of a secret without a link does not write the links" test "$(stat -f %i "$SECRET_PASSWORDS_LINKS")" = "$ino"
for i in 1 2 3 4 5 6; do echo v | s set "P_R$i" 2>/dev/null; printf 'P_R%s\tshop.test\tgo\n' "$i" >> "$SECRET_PASSWORDS_LINKS"; done
for i in 1 2 3 4 5 6; do s rm "P_R$i" 2>/dev/null & done; wait
check "056: rm at the same time keeps the other links" test "$(grep -c '^P_K[1-8].shop.test.keep$' "$SECRET_PASSWORDS_LINKS")" = 8
check "056: no temporary file stays" bash -c '[ -z "$(ls "$1".* 2>/dev/null)" ]' _ "$SECRET_PASSWORDS_LINKS"
echo v | s set P_NL 2>/dev/null
s mv -f P_NL P_K1 2>/dev/null
check "057: mv -f: the link of the replaced secret is gone" test "$(grep -c '^P_K1.' "$SECRET_PASSWORDS_LINKS")" = 0
check "057: mv -f: the other links stay" test "$(grep -c '^P_K[2-8].' "$SECRET_PASSWORDS_LINKS")" = 7
rm -f "$SECRET_PASSWORDS_LINKS"
check "046: the key of the extension gives the ID that the native host allows" \
  test "$(perl -MJSON::PP -0 -ne 'print decode_json($_)->{key}' "$ROOT/helper/passwords/extension/manifest.json" | openssl base64 -d -A | shasum -a 256 | cut -c1-32 | tr 0-9a-f a-p)" = pejdijmoenmkgeppbflobdenhhabjlaj
check "046: the extension asks only for nativeMessaging" test "$(perl -MJSON::PP -0 -ne 'print join ",", @{decode_json($_)->{permissions}}' "$ROOT/helper/passwords/extension/manifest.json")" = nativeMessaging
check "046: bridge.js: big numbers, the group of RFC 5054 and the API" test "$(osascript -l JavaScript - "$ROOT/helper/passwords/extension/bridge.js" 2>&1 <<'JS'
ObjC.import("Foundation");
function run(argv) {
  var s = $.NSString.stringWithContentsOfFileEncodingError(argv[0], 4, null).js;
  var f = new Function("chrome", "crypto", "TextEncoder", "TextDecoder", s + "; return { modPow, bigToBytes, bytesToBig, N, api: globalThis.api };");
  var r = f({}, {}, function () {}, function () {});
  var h = r.N.toString(16);
  return [h.length, h.slice(0, 24), h.slice(-16), r.modPow(5n, 117n, 19n), r.bytesToBig(r.bigToBytes(65536n)), r.bigToBytes(1n, 384).length, Object.keys(r.api).sort().join(",")].join(" ");
}
JS
)" = "768 ffffffffffffffffc90fdaa2 ffffffffffffffff 1 65536 384 compare,finishPairing,hello,push,startPairing,take"
check "055: bridge.js: a timeout ends the session, a late answer goes nowhere" test "$(osascript -l JavaScript - "$ROOT/helper/passwords/extension/bridge.js" 2>&1 <<'JS'
ObjC.import("Foundation");
function run(argv) {
  var s = $.NSString.stringWithContentsOfFileEncodingError(argv[0], 4, null).js;
  var ports = [], timers = [];
  var chrome = { runtime: { connectNative: function () {
    var p = { closed: false, onMessage: { addListener: function (f) { p.message = f; } }, onDisconnect: { addListener: function () {} },
              postMessage: function () {}, disconnect: function () { p.closed = true; } };
    ports.push(p); return p; } } };
  var f = new Function("chrome", "crypto", "TextEncoder", "TextDecoder", "setTimeout", "clearTimeout",
    s + "; session = { key: 1 }; return { request, session: () => session, waiting: () => !!waiter };");
  var r = f(chrome, {}, function () {}, function () {}, function (f) { timers.push(f); return 0; }, function () {});
  var any = function () { return true; };
  r.request({}, any, 1).catch(function () {});
  timers[0]();
  var ended = ports[0].closed && r.session() === null;
  r.request({}, any, 1).catch(function () {});
  ports[0].message({ late: true });
  var kept = r.waiting();
  ports[1].message({ own: true });
  return [ended, kept, r.waiting(), ports.length].join(" ");
}
JS
)" = "true true false 2"
check "046: bridge.js: each message of an item has a url (the helper of macOS stops without it)" grep -q 'const msg = { cmd, tabId: 0, frameId: 0, url: body.URL || body.NURL || ""' "$ROOT/helper/passwords/extension/bridge.js"
for c in 'build/secret-passwords pull --extension x --code-command y' \
         'echo x | ~/tools/build/secret-passwords-test push' \
         'SECRET_PASSWORDS_CODE=123456 secret passwords push X' \
         'SECRET_PASSWORDS_HELPER=./x secret passwords status'; do
  check "046: hook blocks: $c" bash -c "$(declare -f hook); HOOK='$HOOK'; hook '$c'; [ \$? -eq 2 ]"
done
for c in 'secret passwords push X --site a.example.com --user u' \
         'secret passwords status' \
         'SECRET_PASSWORDS_BROWSER=com.brave.Browser secret passwords status' \
         'codesign -dv build/secret-passwords'; do
  check "046: hook passes: $c" bash -c "$(declare -f hook); HOOK='$HOOK'; hook '$c'"
done
if command -v swiftc >/dev/null 2>&1 && "$ROOT/helper/passwords/build.sh" Test "$TMP/pwb" >/dev/null 2>&1; then
  PH="$TMP/pwb/secret-passwords-test"
  PX="--extension '$ROOT/helper/passwords/extension' --code-command /usr/bin/false"
  check "046: helper: a bad hex value: exit 2" bash -c "printf 'A\tshop.example.com\tu\tzz\n' | '$PH' push $PX 2>/dev/null; [ \$? = 2 ]"
  check "046: helper: a site with a slash: exit 2" bash -c "printf 'A\tshop.example.com/x\tu\t6161\n' | '$PH' push $PX 2>/dev/null; [ \$? = 2 ]"
  check "046: helper: no items: exit 2" bash -c "'$PH' status $PX </dev/null 2>/dev/null; [ \$? = 2 ]"
  check "046: helper: an unknown option: exit 2" bash -c "'$PH' push --nope x </dev/null 2>/dev/null; [ \$? = 2 ]"
  check "046: helper: an app with another signature is not a browser" bash -c "out=\$(SECRET_PASSWORDS_TEST_APP=/System/Applications/Calculator.app '$PH' browser 2>&1); [ \$? = 3 ] && [[ \$out == *'not an accepted browser'* ]]"
  check "046: helper: SECRET_PASSWORDS_BROWSER outside the list" bash -c "out=\$(SECRET_PASSWORDS_BROWSER=com.apple.Safari '$PH' browser 2>&1); [ \$? = 3 ] && [[ \$out == *'not an accepted browser'* ]]"
else
  echo "skip  046: helper checks (no swiftc)"
fi

# --- 002: names cache
echo v | s set N_A 2>/dev/null
check "names cache: updated by set" grep -qx N_A "$SECRET_NAMES_CACHE"
check "names cache: mode 600" test "$(stat -f %Lp "$SECRET_NAMES_CACHE")" = 600
check "names cache: no values" bash -c "! grep -q clip-value '$SECRET_NAMES_CACHE'"
s rm N_A 2>/dev/null
check "names cache: updated by rm" bash -c "! grep -qx N_A '$SECRET_NAMES_CACHE'"

# --- 002: expiry
echo v | s set -x 2030-01-31 -c 'with expiry' X_A 2>/dev/null
check "set -x stores the date" bash -c "'$SECRET' ls -l | grep -q '^X_A  *2030-01-31 with expiry\$'"
# this check failed once on CI (2026-12-18) with no reason in the log: show it
echo v2 | s set X_A 2>"$TMP/xa.err" || cat "$TMP/xa.err"
s ls -l 2>&1 | grep -q '^X_A  *2030-01-31' || { echo "note: X_A after set:"; cat "$TMP/xa.err"; s ls -l 2>&1 | grep X_A; }
check "set without -x keeps the date" bash -c "'$SECRET' ls -l | grep -q '^X_A  *2030-01-31'"
s note X_A 'new comment' 2>/dev/null
check "note keeps the date" bash -c "'$SECRET' ls -l | grep -q '^X_A  *2030-01-31 new comment\$'"
s expire X_A none 2>/dev/null
check "expire none removes the date" bash -c "! '$SECRET' ls -l | grep -q '^X_A  *2030'"
check "bad date rejected" bash -c "! '$SECRET' expire X_A 2026-13-01 && ! '$SECRET' expire X_A 2026-02-30"
past="$(date -v-3d +%Y-%m-%d)"; soon="$(date -v+5d +%Y-%m-%d)"; later="$(date -v+90d +%Y-%m-%d)"
echo v | s set -x "$past" X_OLD 2>/dev/null
echo v | s set -x "$soon" X_SOON 2>/dev/null
echo v | s set -x "$later" X_LATER 2>/dev/null
exp="$(s ls --expiring)"
check "expiring: expired listed" bash -c "grep -q '^EXPIRED  X_OLD ' <<< '$exp'"
check "expiring: soon listed with days" bash -c "grep -q '^soon     X_SOON .*(5 days)' <<< '$exp'"
check "expiring: later not listed" bash -c "! grep -q X_LATER <<< '$exp'"
check "expiring 100: later listed" bash -c "'$SECRET' ls --expiring 100 | grep -q X_LATER"
check "run warns about an expired secret" bash -c "'$SECRET' run X_OLD -- true 2>&1 | grep -q 'warning: X_OLD expired'"
check "run with an expired secret still works" s run X_OLD -- true
printf 'O=secret:X_OLD\n' > old.env
check "check warns about an expired secret" bash -c "'$SECRET' check old.env 2>&1 | grep -q 'warning: X_OLD expired'"

# --- 002: mv
echo mv-value | s set -c 'moved comment' -x 2031-05-05 MV_A 2>/dev/null
out="$(s mv MV_A MV_B 2>&1)"
check "mv: value moved" test "$(s get MV_B)" = mv-value
check "mv: comment and date moved" bash -c "'$SECRET' ls -l | grep -q '^MV_B  *2031-05-05 moved comment\$'"
check "mv: OLD removed" bash -c "! '$SECRET' has MV_A"
check "mv: hint about references" bash -c "grep -q 'update references secret:MV_A' <<< '$out'"
echo other | s set MV_C 2>/dev/null
check "mv: refuses an existing NEW" bash -c "! '$SECRET' mv MV_B MV_C"
check "mv: both kept after refusal" bash -c "[ \"\$('$SECRET' get MV_B)\" = mv-value ] && [ \"\$('$SECRET' get MV_C)\" = other ]"
s mv -f MV_B MV_C 2>/dev/null
check "mv -f replaces NEW" test "$(s get MV_C)" = mv-value

# --- 002: completion
check "completion: zsh syntax" zsh -n "$ROOT/completions/_secret"

# --- 003: export and restore into a second temporary keychain
KC2="$TMP/second.keychain-db"
printf 'create-keychain -p "test" "%s"\n' "$KC2" | security -i >/dev/null
trap 'security delete-keychain "$SECRET_KEYCHAIN" 2>/dev/null; security delete-keychain "$KC2" 2>/dev/null; rm -rf "$TMP"' EXIT
PW='correct horse battery'
printf '%s' "$TRICKY" | s set -c 'Комментарий «бэкапа»' -x 2032-02-02 B_TRICKY 2>/dev/null
s2() { SECRET_KEYCHAIN="$KC2" "$SECRET" "$@"; }
n_src="$(s ls | wc -l | tr -d ' ')"
out="$(echo "$PW" | s export --pass-stdin "$TMP/backup.enc" 2>&1)"
check "export: message with count" test "$out" = "exported: $n_src secrets to $TMP/backup.enc"
check "export: file mode 600" test "$(stat -f %Lp "$TMP/backup.enc")" = 600
check "export: no plain names, values or comments" bash -c "! grep -qaE 'B_TRICKY|mask-me|clip-value|correct horse|secret-cli-export' '$TMP/backup.enc' && ! grep -qa \"\$(printf 'Комментарий')\" '$TMP/backup.enc'"
check "export: refuses an existing file" bash -c "! echo '$PW' | '$SECRET' export --pass-stdin '$TMP/backup.enc'"
check "export -f replaces the file" bash -c "echo '$PW' | '$SECRET' export -f --pass-stdin '$TMP/backup.enc'"
check "export: short password rejected" bash -c "! echo short | '$SECRET' export --pass-stdin '$TMP/short.enc' && [ ! -e '$TMP/short.enc' ]"
check "export: logged without names" bash -c "tail -1 '$SECRET_LOG' | grep -q \$'\\texport\\thuman\\t\\*\\t$n_src secrets'"

out="$(echo "$PW" | s2 restore --pass-stdin "$TMP/backup.enc" 2>&1)"
check "restore: message" test "$out" = "restored: $n_src, skipped: 0"
check "restore: same names" test "$(s ls)" = "$(s2 ls)"
check "restore: same values, comments and dates" test "$(s ls -l)" = "$(s2 ls -l)"
check "restore: tricky value intact" test "$(s2 get B_TRICKY)" = "$TRICKY"
bad=0; for n in $(s ls); do [ "$(s get "$n")" = "$(s2 get "$n")" ] || bad=1; done
check "restore: every value equal" test $bad -eq 0

echo changed | s2 set B_TRICKY 2>/dev/null
out="$(echo "$PW" | s2 restore --pass-stdin "$TMP/backup.enc" 2>&1)"
check "restore: existing skipped" bash -c "grep -q 'restored: 0, skipped: $n_src' <<< '$out'"
check "restore: skipped value kept" test "$(s2 get B_TRICKY)" = changed
echo "$PW" | s2 restore -f --pass-stdin "$TMP/backup.enc" 2>/dev/null
check "restore -f replaces" test "$(s2 get B_TRICKY)" = "$TRICKY"

check "restore: wrong password fails" bash -c "! echo 'wrong password 1' | SECRET_KEYCHAIN='$KC2' '$SECRET' restore -f --pass-stdin '$TMP/backup.enc'"
cp "$TMP/backup.enc" "$TMP/damaged.enc"
printf 'X' | dd of="$TMP/damaged.enc" bs=1 seek=100 conv=notrunc 2>/dev/null
echo changed-again | s2 set B_TRICKY 2>/dev/null
check "restore: damaged file fails" bash -c "! echo '$PW' | SECRET_KEYCHAIN='$KC2' '$SECRET' restore -f --pass-stdin '$TMP/damaged.enc'"
check "restore: keychain unchanged after a failure" test "$(s2 get B_TRICKY)" = changed-again
check "restore: not a backup fails" bash -c "printf 'x\n' | openssl enc -aes-256-cbc -pbkdf2 -iter 600000 -md sha256 -salt -pass pass:'$PW' -out '$TMP/other.enc' && ! echo '$PW' | SECRET_KEYCHAIN='$KC2' '$SECRET' restore --pass-stdin '$TMP/other.enc'"

# --- 006: masking under Claude Code and encoded values
printf '%s' 'p@ss/word+long=1' | s set AM_A 2>/dev/null
printf '%s' 'short' | s set AM_S 2>/dev/null
check "agent: masked without --mask" test "$(CLAUDECODE=1 s run AM_A -- sh -c 'echo "$AM_A"')" = '***'
check "agent: --no-mask ignored with a warning" bash -c "out=\$(CLAUDECODE=1 '$SECRET' run --no-mask AM_A -- sh -c 'echo \"\$AM_A\"' 2>&1); grep -qx '\*\*\*' <<< \"\$out\" && grep -q 'ignored for the agent' <<< \"\$out\""
check "human: no mask without the flag" test "$(s run AM_A -- sh -c 'echo "$AM_A"')" = 'p@ss/word+long=1'
check "human: --no-mask beats SECRET_RUN_MASK" test "$(SECRET_RUN_MASK=1 s run --no-mask AM_A -- sh -c 'echo "$AM_A"')" = 'p@ss/word+long=1'
check "agent: env dump masked" bash -c "! CLAUDECODE=1 '$SECRET' run AM_A -- env | grep -q 'p@ss/word'"
check "agent: python environ dump masked" bash -c "! CLAUDECODE=1 '$SECRET' run AM_A -- python3 -c 'import os; print(os.environ)' | grep -q 'p@ss/word'"
check "mask: base64" test "$(s run --mask AM_A -- sh -c 'printf %s "$AM_A" | base64')" = '***'
check "mask: base64 without padding" test "$(s run --mask AM_A -- sh -c 'printf %s "$AM_A" | base64 | tr -d =')" = '***'
check "mask: URL-safe base64" test "$(s run --mask AM_A -- sh -c 'printf %s "$AM_A" | base64 | tr "+/" "-_"')" = '***'
check "mask: URL encoding" test "$(s run --mask AM_A -- sh -c 'echo "x=p%40ss%2Fword%2Blong%3D1"')" = 'x=***'
check "mask: URL encoding with lower-case hex" test "$(s run --mask AM_A -- sh -c 'echo "p%40ss%2fword%2blong%3d1"')" = '***'
check "mask: short value masked as is" test "$(s run --mask AM_S -- sh -c 'echo "$AM_S"')" = '***'
check "mask: short value not masked in base64" test "$(s run --mask AM_S -- sh -c 'printf %s "$AM_S" | base64')" = 'c2hvcnQ='

# --- 004, 007: protected mode on the test build of the helper (Touch ID is an answer from a file)
REAL_HELPER="$ROOT/build/secret-auth"
TH="$TMP/th/secret-auth"
mkdir -p "$TMP/th"
if swiftc -swift-version 5 -O -D SECRET_TEST "$ROOT/helper/secret-auth.swift" -o "$TH" 2>/dev/null \
    && codesign -f -s - -o runtime "$TH" 2>/dev/null; then
  KC3="$TMP/third.keychain-db"
  printf 'create-keychain -p "test" "%s"\n' "$KC3" | security -i >/dev/null
  trap 'for k in "$SECRET_KEYCHAIN" "$KC2" "$KC3" "${KC9:-}"; do security delete-keychain "$k" 2>/dev/null; done; rm -rf "$TMP"' EXIT
  export SECRET_TEST_AUTH="$TMP/auth-answer" SECRET_TEST_AUTH_LOG="$TMP/auth-log" SECRET_AUTH_STAMP="$TMP/auth-stamp"
  echo allow > "$SECRET_TEST_AUTH"
  s3() { SECRET_KEYCHAIN="$KC3" SECRET_AUTH_HELPER="$TH" SECRET_NO_DIALOG= "$SECRET" "$@"; }
  calls() { [ -f "$SECRET_TEST_AUTH_LOG" ] && wc -l < "$SECRET_TEST_AUTH_LOG" | tr -d ' ' || echo 0; }
  owner() { "$TH" owner "$KC3" "$@"; }

  printf '%s' "$TRICKY" | s3 set -c 'comment a' -x 2031-01-01 P_A 2>/dev/null
  echo second-value | s3 set P_B 2>/dev/null
  check "touchid: off at the start" bash -c "$(declare -f s3); TH='$TH' KC3='$KC3' SECRET='$SECRET'; s3 touchid status | grep -q '^touchid: off'"
  check "off: items belong to security" test "$(owner P_A P_B | tr '\n' ' ')" = 'foreign foreign '
  out="$(s3 touchid on 2>&1)"
  check "touchid on: 2 secrets moved" bash -c "grep -q 'touchid: on, 2 secrets moved' <<< '$out'"
  check "on: items belong to the helper" test "$(owner P_A P_B | tr '\n' ' ')" = 'mine mine '
  check "on: status with grace" bash -c "$(declare -f s3); TH='$TH' KC3='$KC3' SECRET='$SECRET'; s3 touchid status | grep -q '^touchid: on, 300s grace, helper built: yes'"
  check "on: comment and date kept" bash -c "SECRET_KEYCHAIN='$KC3' '$SECRET' ls -l | grep -q '^P_A  *2031-01-01 comment a\$'"
  check "on: policy hidden in ls" bash -c "! SECRET_KEYCHAIN='$KC3' '$SECRET' ls | grep -q __secret-cli"
  if [ -x "$REAL_HELPER" ]; then
    check "on: another helper build cannot read (no dialog)" bash -c "! '$REAL_HELPER' read '$KC3' r P_A 2>/dev/null; [ \"\$('$REAL_HELPER' owner '$KC3' P_A)\" = foreign ]"
  fi
  rm -f "$SECRET_AUTH_STAMP"
  n="$(calls)"
  check "on: get returns the value" test "$(s3 get P_A)" = "$TRICKY"
  check "on: get asked once with the reason" bash -c "[ \$(wc -l < '$SECRET_TEST_AUTH_LOG') -eq $((n + 1)) ] && tail -1 '$SECRET_TEST_AUTH_LOG' | grep -qx 'read P_A'"
  n="$(calls)"; s3 get P_A >/dev/null
  check "on: no new question in the grace time" test "$(calls)" = "$n"
  s3 touchid grace 0 2>/dev/null
  n="$(calls)"
  check "on: run reads both values" test "$(s3 run P_A X=P_B -- sh -c 'printf "%s|%s" "$P_A" "$X"')" = "$TRICKY|second-value"
  check "on: run asks once for all names" bash -c "[ \$(wc -l < '$SECRET_TEST_AUTH_LOG') -eq $((n + 1)) ] && tail -1 '$SECRET_TEST_AUTH_LOG' | grep -qE '^use P_A P_B for a shell command( in [A-Za-z0-9._-]+)?\$'"
  n="$(calls)"; s3 get P_B >/dev/null; s3 get P_B >/dev/null
  check "on: grace 0 asks each time" test "$(calls)" = "$((n + 2))"
  check "on: SECRET_NO_DIALOG=1 stops get" bash -c "! SECRET_KEYCHAIN='$KC3' SECRET_AUTH_HELPER='$TH' SECRET_NO_DIALOG=1 '$SECRET' get P_A"
  echo deny > "$SECRET_TEST_AUTH"
  check "on: refusal stops get without output" bash -c "out=\$(SECRET_KEYCHAIN='$KC3' SECRET_AUTH_HELPER='$TH' SECRET_NO_DIALOG= '$SECRET' get P_A 2>/dev/null); [ -z \"\$out\" ]"
  check "on: refusal stops run" bash -c "! SECRET_KEYCHAIN='$KC3' SECRET_AUTH_HELPER='$TH' SECRET_NO_DIALOG= '$SECRET' run P_A -- echo ran"
  check "on: grace change needs a confirmation" bash -c "! SECRET_KEYCHAIN='$KC3' SECRET_AUTH_HELPER='$TH' SECRET_NO_DIALOG= '$SECRET' touchid grace 600"
  echo allow > "$SECRET_TEST_AUTH"
  s3 touchid grace 300 2>/dev/null

  check "052: the helper refuses its policy item in write, attrs and delete" bash -c "! printf 'v1 grace=60 key=%064d' 1 | '$TH' write '$KC3' __secret-cli.policy 2>/dev/null && ! '$TH' attrs '$KC3' __secret-cli.policy 2>/dev/null && ! '$TH' delete '$KC3' __secret-cli.policy 2>/dev/null && [ \"\$('$TH' policy show '$KC3')\" = grace=300 ]"
  check "052: grace of the file keychain is 3600 at most" bash -c "! '$TH' policy grace '$KC3' 3601 2>/dev/null && [ \"\$('$TH' policy show '$KC3')\" = grace=300 ]"

  echo third-value | s3 set P_B 2>/dev/null
  check "on: set updates a helper item" bash -c "[ \"\$('$TH' owner '$KC3' P_B)\" = mine ] && [ \"\$(SECRET_KEYCHAIN='$KC3' SECRET_AUTH_HELPER='$TH' SECRET_NO_DIALOG= '$SECRET' get P_B)\" = third-value ]"
  s3 gen -c generated P_G 2>/dev/null
  check "on: gen creates a helper item" test "$(owner P_G)" = mine
  n="$(calls)"
  s3 note P_A 'new comment' 2>/dev/null; s3 expire P_A 2032-02-02 2>/dev/null
  check "on: note and expire without a question" test "$(calls)" = "$n"
  check "on: note and expire written" bash -c "SECRET_KEYCHAIN='$KC3' '$SECRET' ls -l | grep -q '^P_A  *2032-02-02 new comment\$'"
  s3 mv P_G P_G2 2>/dev/null
  check "on: mv keeps the item with the helper" bash -c "[ \"\$('$TH' owner '$KC3' P_G2 P_G | tr '\n' ' ')\" = 'mine missing ' ]"
  check "on: copy" bash -c "SECRET_KEYCHAIN='$KC3' SECRET_AUTH_HELPER='$TH' SECRET_NO_DIALOG= '$SECRET' copy P_B 1 2>/dev/null && [ \"\$(cat '$TMP/clip')\" = third-value ]"
  out="$(echo "$PW" | s3 export -f --pass-stdin "$TMP/p.enc" 2>&1)"
  check "on: export reads all items" bash -c "grep -q 'exported: 3 secrets' <<< '$out'"
  printf 'A=secret:P_A\nB=secret:P_B\nPORT=1\n' > p.env
  check "on: check works without a question" bash -c "SECRET_KEYCHAIN='$KC3' '$SECRET' check p.env | grep -c '^ok' | grep -qx 2"
  printf 'IMP_X=imported-value\n' > imp.env
  s3 import -p P_ imp.env 2>/dev/null
  check "on: import creates helper items" test "$(owner P_IMP_X)" = mine
  check "on: import rewrites the file" grep -qx 'IMP_X=secret:P_IMP_X' imp.env
  s3 rm P_IMP_X 2>/dev/null
  check "on: rm" test "$(owner P_IMP_X)" = missing
  s3 rm P_G2 2>/dev/null
  echo "$PW" | s3 restore --pass-stdin "$TMP/p.enc" 2>/dev/null
  check "on: restore creates helper items" bash -c "[ \"\$('$TH' owner '$KC3' P_G2)\" = mine ] && [ -n \"\$(SECRET_KEYCHAIN='$KC3' SECRET_AUTH_HELPER='$TH' SECRET_NO_DIALOG= '$SECRET' get P_G2)\" ]"
  printf '%s' 'stale' | "$TH" write "$KC3" 'P_B#new'
  echo fixed-value | s3 set P_B 2>/dev/null
  security delete-generic-password -a secret-cli -s P_B "$KC3" >/dev/null 2>&1
  printf 'add-generic-password -a secret-cli -s P_B -w "foreign" "%s"\n' "$KC3" | security -i >/dev/null
  printf '%s' 'stale' | "$TH" write "$KC3" 'P_B#new'
  echo fixed-value | s3 set P_B 2>/dev/null
  check "on: interrupted move with a stale NAME#new finishes" bash -c "[ \"\$('$TH' owner '$KC3' P_B 'P_B#new' | tr '\n' ' ')\" = 'mine missing ' ] && [ \"\$(SECRET_KEYCHAIN='$KC3' SECRET_AUTH_HELPER='$TH' SECRET_NO_DIALOG= '$SECRET' get P_B)\" = fixed-value ]"

  security delete-generic-password -a secret-cli -s P_B "$KC3" >/dev/null 2>&1
  printf 'add-generic-password -a secret-cli -s P_B -w "attacker" "%s"\n' "$KC3" | security -i >/dev/null
  check "on: a replaced item is refused" bash -c "out=\$(SECRET_KEYCHAIN='$KC3' SECRET_AUTH_HELPER='$TH' SECRET_NO_DIALOG= '$SECRET' get P_B 2>&1); [[ \$out == *'not protected: P_B'* ]] && [[ \$out != *attacker* ]]"
  echo fixed-value | s3 set P_B 2>/dev/null
  check "on: set takes the item back" test "$(owner P_B)" = mine

  s3 touchid grace 300 2>/dev/null
  echo "$(date +%s) 0000" > "$SECRET_AUTH_STAMP"
  n="$(calls)"; s3 get P_A >/dev/null
  check "on: a forged grace stamp is refused" test "$(calls)" = "$((n + 1))"

  out="$(s3 touchid off 2>&1)"
  check "touchid off: secrets moved back" bash -c "grep -q 'touchid: off, 3 secrets moved back' <<< '$out'"
  check "off: items belong to security again" test "$(owner P_A P_B P_G2 | tr '\n' ' ')" = 'foreign foreign foreign '
  check "off: values kept" bash -c "[ \"\$(SECRET_KEYCHAIN='$KC3' '$SECRET' get P_A)\" = '$(printf '%s' "$TRICKY" | sed "s/'/'\\\\''/g")' ] && [ \"\$(SECRET_KEYCHAIN='$KC3' '$SECRET' get P_B)\" = fixed-value ]"
  check "off: comment and date kept" bash -c "SECRET_KEYCHAIN='$KC3' '$SECRET' ls -l | grep -q '^P_A  *2032-02-02 new comment\$'"
  check "off: no temporary items left" bash -c "! security dump-keychain '$KC3' | grep -q -e '#plain' -e '#new'"
  check "off: status" bash -c "$(declare -f s3); TH='$TH' KC3='$KC3' SECRET='$SECRET'; s3 touchid status | grep -q '^touchid: off'"

  TH2="$TMP/th/secret-auth-2"
  { cat "$ROOT/helper/secret-auth.swift"; echo "// test build 2"; } > "$TMP/th/v2.swift"
  swiftc -swift-version 5 -O -D SECRET_TEST "$TMP/th/v2.swift" -o "$TH2" 2>/dev/null && codesign -f -s - -o runtime "$TH2" 2>/dev/null
  s3 touchid on 2>/dev/null
  out="$(s3 __rehelper "$TH2" 2>&1)"
  check "rehelper: 3 secrets moved" bash -c "grep -q 'rehelper: 3 secrets moved' <<< '$out'"
  check "rehelper: new build owns items and policy" test "$("$TH2" owner "$KC3" P_A P_B P_G2 __secret-cli.policy | tr '\n' ' ')" = 'mine mine mine mine '
  check "rehelper: old build is refused" test "$("$TH" owner "$KC3" P_A)" = foreign
  check "rehelper: values kept" test "$(SECRET_KEYCHAIN="$KC3" SECRET_AUTH_HELPER="$TH2" SECRET_NO_DIALOG= "$SECRET" get P_B)" = fixed-value
  check "rehelper: comment and date kept" bash -c "SECRET_KEYCHAIN='$KC3' '$SECRET' ls -l | grep -q '^P_A  *2032-02-02 new comment\$'"
  check "rehelper: grace kept" bash -c "[ \"\$('$TH2' policy show '$KC3')\" = grace=300 ]"
  check "rehelper: second run moves nothing" bash -c "SECRET_KEYCHAIN='$KC3' SECRET_AUTH_HELPER='$TH' SECRET_NO_DIALOG= '$SECRET' __rehelper '$TH2' 2>&1 | grep -q 'rehelper: 0 secrets moved'"
  SECRET_KEYCHAIN="$KC3" SECRET_AUTH_HELPER="$TH2" SECRET_NO_DIALOG= "$SECRET" touchid off 2>/dev/null
  check "rehelper: off with the new build" test "$("$TH2" owner "$KC3" P_A)" = foreign

  printf '%s' 'no-policy-value' | "$TH" write "$KC3" NP_A
  n="$(calls)"
  check "no policy: get goes through the helper" test "$(s3 get NP_A)" = no-policy-value
  s3 get NP_A >/dev/null
  check "no policy: Touch ID each time" test "$(calls)" = "$((n + 2))"

  if [ -x "$REAL_HELPER" ]; then
    mkdir -p "$TMP/home/Library/Keychains"
    ln -s "$SECRET_KEYCHAIN" "$TMP/home/Library/Keychains/secrets.keychain-db"
    ln -s "$SECRET_KEYCHAIN" "$TMP/alias.keychain-db"
    check "override works with a test keychain" bash -c "SECRET_AUTH_HELPER=/nonexistent '$SECRET' touchid status | grep -q 'helper built: no'"
    check "override ignored for the default keychain via another path" bash -c "HOME='$TMP/home' SECRET_KEYCHAIN='$TMP/alias.keychain-db' SECRET_AUTH_HELPER=/nonexistent '$SECRET' touchid status | grep -q 'helper built: yes'"
  fi
fi

finish
