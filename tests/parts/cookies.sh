#!/bin/bash
# Cookies, jars, the Orca browser and the Safari tab. Run all files with tests/run.sh, or this one alone.
. "$(dirname "$0")/../lib.sh"
seed

# --- 027: Safari cookies (a synthetic Cookies.binarycookies, no Safari, no Full Disk Access)
CK_DIR="$ROOT/build/test"
CK="$CK_DIR/secret-cookies-test"
if [ ! -x "$CK" ] || [ "$(cat "$CK_DIR/secret-cookies-test.src-sha256" 2>/dev/null)" != "$(shasum -a 256 "$ROOT/helper/cookies/main.swift" | cut -d' ' -f1)" ]; then
  "$ROOT/helper/cookies/build.sh" Test "$CK_DIR" >/dev/null 2>&1 || rm -f "$CK"
fi
# fixture: a directory like Safari's Library, the default profile and profiles in WebsiteDataStore/<UUID>
CKS="$TMP/safari"
UA=AAAAAAAA-1111-2222-3333-444444444444
UB=BBBBBBBB-1111-2222-3333-444444444444
CKF="$CKS/Cookies/Cookies.binarycookies"
if [ -x "$CK" ]; then
  mkdir -p "$TMP/mkc"
  cat > "$TMP/mkc/main.swift" <<'SWIFT'
import Foundation
func le32(_ v: Int) -> [UInt8] { [UInt8(v & 255), UInt8((v >> 8) & 255), UInt8((v >> 16) & 255), UInt8((v >> 24) & 255)] }
func be32(_ v: Int) -> [UInt8] { le32(v).reversed() }
func le64(_ d: Double) -> [UInt8] { let b = d.bitPattern; return (0..<8).map { UInt8((b >> UInt64(8 * $0)) & 255) } }
// domain, name, path, value, flags, expiry (Mac epoch seconds, 0 = none)
// argv: output file, row set (default, profile-a)
typealias Row = (String, String, String, String, Int, Double)
let sets: [String: [Row]] = [
    "default": [
        (".shop.test", "sid", "/", "VAL-SID-1", 5, 802000000),
        ("www.shop.test", "pref", "/", "VAL-PREF", 0, 0),
        (".shop.test", "dup", "/a", "VAL-DUP-A", 1, 0),
        (".shop.test", "dup", "/b", "VAL-DUP-B", 1, 0),
        (".other.test", "sid", "/", "VAL-OTHER", 1, 0),
        (".shop.test", "shared", "/", "VAL-SH-DEF", 1, 802000000),
        (".shop.test", "split", "/x", "VAL-SPLIT-X", 1, 0),
        (".shop.test", "JSESSIONID", "/", "VAL-JSID", 1, 802000000),
    ],
    "profile-a": [
        (".shop.test", "onlyp", "/", "VAL-ONLY-P", 1, 802000000),
        (".shop.test", "shared", "/", "VAL-SH-PROF", 1, 810000000),
        (".shop.test", "split", "/y", "VAL-SPLIT-Y", 1, 0),
    ],
]
let rows = sets[CommandLine.arguments[2]]!
func record(_ r: Row) -> [UInt8] {
    let strs = [r.0, r.1, r.2, r.3].map { Array($0.utf8) + [0] }
    var offs: [Int] = []
    var o = 56
    for s in strs { offs.append(o); o += s.count }
    var b = le32(o) + le32(0) + le32(r.4) + le32(0)
    for x in offs { b += le32(x) }
    b += [UInt8](repeating: 0, count: 8) + le64(r.5) + le64(0)
    for s in strs { b += s }
    return b
}
let recs = rows.map(record)
var page = be32(0x100) + le32(recs.count)
var off = 8 + 4 * recs.count + 4
for r in recs { page += le32(off); off += r.count }
page += le32(0)
for r in recs { page += r }
let file = Array("cook".utf8) + be32(1) + be32(page.count) + page
try! Data(file).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
SWIFT
  mkdir -p "$CKS/Cookies" "$CKS/WebKit/WebsiteDataStore/$UA/Cookies" "$CKS/WebKit/WebsiteDataStore/$UB"
  swiftc -swift-version 5 "$TMP/mkc/main.swift" -o "$TMP/mkc/mk" 2>/dev/null && "$TMP/mkc/mk" "$CKF" default \
    && "$TMP/mkc/mk" "$CKS/WebKit/WebsiteDataStore/$UA/Cookies/Cookies.binarycookies" profile-a
fi
if [ ! -s "$CKF" ]; then
  echo "skip  027: no test build of the cookies helper or the fixture (swiftc is needed)"
else
  export SECRET_TEST_SAFARI="$CKS" SECRET_COOKIES_HELPER="$CK"
  TAB=$'\t'
  check "027: list shows name, path, flags and date" bash -c "'$CK' list shop.test | grep -qE '^sid${TAB}/${TAB}Secure,HTTPOnly${TAB}20[0-9]{2}-[0-9]{2}-[0-9]{2}${TAB}default\$'"
  check "027: list shows no value" bash -c "! '$CK' list shop.test | grep -q VAL-"
  check "027: list: a cookie without flags and date" bash -c "'$CK' list www.shop.test | grep -qx \"pref${TAB}/${TAB}-${TAB}-${TAB}default\""
  check "027: list: a leading-dot cookie covers a subdomain" bash -c "'$CK' list api.shop.test | grep -q '^sid'"
  check "027: list: a host-only cookie does not cover its parent" bash -c "! '$CK' list shop.test | grep -q '^pref'"
  check "027: list: other domains are not mixed in" bash -c "! '$CK' list shop.test | grep -q other"
  check "027: list: an empty domain exits 0 with no output" bash -c "out=\$('$CK' list none.test); [ \$? -eq 0 ] && [ -z \"\$out\" ]"
  check "027: value" test "$("$CK" value shop.test sid)" = VAL-SID-1
  check "027: value of the other domain" test "$("$CK" value other.test sid)" = VAL-OTHER
  check "027: value: several paths need PATH, no value shown" bash -c "out=\$('$CK' value shop.test dup 2>&1); [ \$? -eq 3 ] && [[ \$out == */a* && \$out == */b* && \$out != *VAL-* ]]"
  check "027: value with PATH" test "$("$CK" value shop.test dup /b)" = VAL-DUP-B
  check "027: value: missing cookie exits 1" bash -c "'$CK' value shop.test nope 2>/dev/null; [ \$? -eq 1 ]"
  mkdir -p "$TMP/safari-noperm/Cookies"; : > "$TMP/safari-noperm/Cookies/Cookies.binarycookies"; chmod 000 "$TMP/safari-noperm/Cookies/Cookies.binarycookies"
  check "027: an unreadable file exits 77" bash -c "SECRET_TEST_SAFARI='$TMP/safari-noperm' '$CK' list x.test 2>/dev/null; [ \$? -eq 77 ]"
  chmod 600 "$TMP/safari-noperm/Cookies/Cookies.binarycookies"
  mkdir -p "$TMP/safari-junk/Cookies"; printf 'cookXXXXXXXX' > "$TMP/safari-junk/Cookies/Cookies.binarycookies"
  check "027: a damaged file is an error, not a crash" bash -c "SECRET_TEST_SAFARI='$TMP/safari-junk' '$CK' list x.test 2>/dev/null; [ \$? -eq 65 ]"
  check "027: cookie ls prints a table without values" bash -c "out=\$('$SECRET' cookie ls shop.test); [[ \$out == *NAME* && \$out == *sid* && \$out != *VAL-* ]]"
  s cookie pull shop.test sid --as CK_SID >/dev/null 2>&1
  check "027: pull stores the value" test "$(s get CK_SID)" = VAL-SID-1
  check "027: pull sets the comment" test "$(s note CK_SID)" = "safari cookie shop.test sid, profile default"
  check "027: pull sets the expiry from the cookie" bash -c "'$SECRET' ls -l | grep -qE '^CK_SID +20[0-9]{2}-[0-9]{2}-[0-9]{2} +safari cookie shop.test sid, profile default\$'"
  s cookie pull www.shop.test pref --as CK_PREF >/dev/null 2>&1
  check "027: pull of a cookie without a date sets no expiry" bash -c "'$SECRET' ls -l | grep -E '^CK_PREF ' | grep -vqE '20[0-9]{2}-[0-9]{2}-[0-9]{2}'"
  check "027: pull: several paths without --path fail, nothing stored" bash -c "! '$SECRET' cookie pull shop.test dup --as CK_DUP 2>/dev/null && ! '$SECRET' has CK_DUP"
  s cookie pull shop.test dup --path /a --as CK_DUP >/dev/null 2>&1
  check "027: pull --path" test "$(s get CK_DUP)" = VAL-DUP-A
  check "027: pull: a missing cookie fails, nothing stored" bash -c "! '$SECRET' cookie pull shop.test nope --as CK_NOPE 2>/dev/null && ! '$SECRET' has CK_NOPE"
  check "027: pull needs --as" bash -c "! '$SECRET' cookie pull shop.test sid 2>/dev/null"
  check "027: pull checks the secret name" bash -c "! '$SECRET' cookie pull shop.test sid --as 'bad name' 2>/dev/null"
  check "027: pull keeps the value out of the output" bash -c "out=\$('$SECRET' cookie pull shop.test sid --as CK_SID 2>&1); [[ \$out != *VAL-* ]]"
  check "027: no helper: unavailable, other commands work" bash -c "out=\$(SECRET_COOKIES_HELPER='$TMP/none' '$SECRET' cookie ls shop.test 2>&1); [ \$? -ne 0 ] && [[ \$out == *'not available'* ]] && '$SECRET' has CK_SID"
  # 029: profiles
  check "029: a cookie only in a profile is listed with its UUID" bash -c "'$SECRET' cookie ls shop.test | grep -E '^onlyp ' | grep -q '$UA\$'"
  s cookie pull shop.test onlyp --as CK_ONLY >/dev/null 2>&1
  check "029: pull of a profile-only cookie" test "$(s get CK_ONLY)" = VAL-ONLY-P
  check "029: pull comment names the profile" test "$(s note CK_ONLY)" = "safari cookie shop.test onlyp, profile $UA"
  s cookie pull shop.test shared --as CK_SH >/dev/null 2>&1
  check "029: same cookie in two profiles: the latest expiry wins" test "$(s get CK_SH)" = VAL-SH-PROF
  check "029: the expiry comes from the chosen cookie" bash -c "'$SECRET' ls -l | grep -E '^CK_SH ' | grep -q ' 2026-09-02 '"
  s cookie pull shop.test shared --profile default --as CK_SHD >/dev/null 2>&1
  check "029: --profile default reads the default profile" test "$(s get CK_SHD)" = VAL-SH-DEF
  check "029: --profile default: expiry of the default cookie" bash -c "'$SECRET' ls -l | grep -E '^CK_SHD ' | grep -q ' 2026-06-01 '"
  check "029: ls --profile shows one profile" bash -c "out=\$('$SECRET' cookie ls --profile $UA shop.test); [[ \$out == *onlyp* && \$out != *pref* ]]"
  check "029: an unknown profile exits 1" bash -c "out=\$('$CK' --profile nope list shop.test 2>&1); [ \$? -eq 1 ] && [[ \$out == *'no Safari profile'* ]]"
  check "029: pull with an unknown profile fails" bash -c "out=\$('$SECRET' cookie pull shop.test sid --profile nope --as CK_NP 2>&1); [ \$? -ne 0 ] && [[ \$out == *'no Safari profile'* ]] && ! '$SECRET' has CK_NP"
  mkdir -p "$TMP/safari-def/Cookies"; cp "$CKF" "$TMP/safari-def/Cookies/"
  check "029: no WebsiteDataStore: only the default profile" bash -c "SECRET_TEST_SAFARI='$TMP/safari-def' '$CK' value shop.test sid | grep -qx VAL-SID-1 && [ \$(SECRET_TEST_SAFARI='$TMP/safari-def' '$CK' path | wc -l) -eq 1 ]"
  check "029: a profile dir without a cookie file is skipped" bash -c "'$CK' list shop.test >/dev/null 2>&1; [ \$? -eq 0 ] && '$CK' list shop.test | grep -q onlyp"
  cp -R "$CKS" "$TMP/safari-bad"; mkdir -p "$TMP/safari-bad/WebKit/WebsiteDataStore/$UB/Cookies"; printf 'cookXXXXXXXX' > "$TMP/safari-bad/WebKit/WebsiteDataStore/$UB/Cookies/Cookies.binarycookies"
  check "029: a damaged profile file exits 65 and names the file" bash -c "SECRET_TEST_SAFARI='$TMP/safari-bad' '$CK' list shop.test >/dev/null 2>'$TMP/bad.err'; rc=\$?; [ \$rc -eq 65 ] && grep -q '$UB' '$TMP/bad.err'"
  check "029: two paths in two profiles exit 3 with both paths" bash -c "out=\$('$CK' value shop.test split 2>&1); [ \$? -eq 3 ] && [[ \$out == */x* && \$out == */y* && \$out != *VAL-* ]]"
  check "029: pull of such a cookie stores nothing" bash -c "! '$SECRET' cookie pull shop.test split --as CK_SPLIT 2>/dev/null && ! '$SECRET' has CK_SPLIT"
  check "029: path lists default and each UUID" bash -c "out=\$('$CK' path); printf '%s\n' \"\$out\" | grep -q '^default${TAB}' && printf '%s\n' \"\$out\" | grep -q '^$UA${TAB}' && printf '%s\n' \"\$out\" | grep -q '^$UB${TAB}'"
  check "029: which prints profile and expiry" bash -c "out=\$('$CK' which shop.test shared); [ \"\$out\" = \"$UA${TAB}2026-09-02\" ]"
  check "029: which and path show no value" bash -c "! { '$CK' which shop.test shared; '$CK' path; } | grep -q VAL-"
  check "029: no secret comment holds a value" bash -c "! '$SECRET' ls -l | grep -q 'VAL-'"
  # 030: pull --all gathers the persistent cookies of the domain into one jar
  s cookie pull shop.test --all --as CK_JAR >/dev/null 2>&1
  check "030: pull --all stores a jar of the persistent cookies" bash -c "j=\$('$SECRET' get CK_JAR | base64 -D); grep -q VAL-SID-1 <<<\"\$j\" && grep -q VAL-ONLY-P <<<\"\$j\" && ! grep -q -e VAL-PREF -e VAL-DUP <<<\"\$j\""
  check "030: pull --all: the latest expiry wins, HttpOnly marked" bash -c "j=\$('$SECRET' get CK_JAR | base64 -D); grep -q VAL-SH-PROF <<<\"\$j\" && ! grep -q VAL-SH-DEF <<<\"\$j\" && grep -q '^#HttpOnly_.shop.test	TRUE	/	TRUE	[0-9]*	sid	VAL-SID-1\$' <<<\"\$j\""
  check "030: pull --all: comment and expiry" bash -c "[ \"\$('$SECRET' note CK_JAR)\" = 'cookie jar shop.test via safari, 4 cookies' ] && '$SECRET' ls -l | grep -E '^CK_JAR ' | grep -qE ' 20[0-9]{2}-[0-9]{2}-[0-9]{2} '"
  check "030: pull --all prints no value" bash -c "out=\$('$SECRET' cookie pull shop.test --all --as CK_JAR 2>&1); [[ \$out != *VAL-* ]]"
  check "030: pull --all takes no NAME" bash -c "! '$SECRET' cookie pull shop.test sid --all --as CK_JAR2 2>/dev/null"
  check "030: pull --all of an empty domain stores nothing" bash -c "! '$SECRET' cookie pull none.test --all --as CK_JAR3 2>/dev/null && ! '$SECRET' has CK_JAR3"
  check "030: ls gives the hint for a known session cookie name" bash -c "'$SECRET' cookie ls shop.test 2>&1 >/dev/null | grep -qF 'session cookie not on disk: capture it with the Safari extension (secret cookie import --as NAME)'"
  check "030: pull --all gives the same hint" bash -c "'$SECRET' cookie pull shop.test --all --as CK_JAR 2>&1 >/dev/null | grep -qF 'session cookie not on disk'"
  unset SECRET_TEST_SAFARI SECRET_COOKIES_HELPER
fi

# --- 030: cookie import, cookie jar, mask of short values
{
  T=$'\t'
  FJAR="$TMP/login.jar"
  printf '# Netscape HTTP Cookie File\n#HttpOnly_.shop.test\tTRUE\t/\tTRUE\t0\tASP.NET_SessionId\tSESSVAL-AAAA\n.shop.test\tTRUE\t/\tFALSE\t1893456000\tpref\tPREFVAL-BBBB\nshop.test\tFALSE\t/\tFALSE\t0\tisEmp\t0\n' > "$FJAR"
  printf '#HttpOnly_.shop.test\tTRUE\t/\tTRUE\t0\tonly1\tONLYVAL-1111\nshop.test\tFALSE\t/\tFALSE\t0\tonly2\tONLYVAL-2222\n' > "$TMP/session.jar"
  printf '.shop.test\tTRUE\t/\tFALSE\t0\t.ASPXAUTH\tAUTHVAL-3333\n' > "$TMP/aspx.jar"
  : > "$TMP/empty.jar"
  s cookie import --as LJ_A < "$FJAR" >/dev/null 2>"$TMP/login.err"
  check "030: import stores a base64 jar (one line, decodes to the jar)" bash -c "v=\$('$SECRET' get LJ_A); [[ \$v != *\$'\n'* ]] && [ \"\$(printf '%s' \"\$v\" | base64 -D)\" = \"\$(cat '$FJAR')\" ]"
  check "030: import comment names the cookies and the session-only ones" test "$(s note LJ_A)" = "cookie jar shop.test via safari extension, 3 cookies, session-only: ASP.NET_SessionId,isEmp"
  check "030: import sets the earliest expiry of the persistent cookies" bash -c "'$SECRET' ls -l | grep -E '^LJ_A ' | grep -q ' 2030-01-01 '"
  check "030: import prints no value" bash -c "! grep -q -e SESSVAL -e PREFVAL '$TMP/login.err'"
  check "030: import comment holds no value" bash -c "! '$SECRET' ls -l | grep -q -e SESSVAL -e PREFVAL"
  s cookie import --as LJ_D --domain other.test < "$FJAR" >/dev/null 2>&1
  check "030: import --domain sets the domain in the comment" bash -c "[[ \$('$SECRET' note LJ_D) == 'cookie jar other.test via safari extension,'* ]]"
  s cookie import --as LJ_S < "$TMP/session.jar" >/dev/null 2>&1
  check "030: all cookies session-only: comment says session, no expiry" bash -c "[ \"\$('$SECRET' note LJ_S)\" = 'cookie jar shop.test via safari extension, 2 cookies, session' ] && ! '$SECRET' ls -l | grep -E '^LJ_S ' | grep -qE '20[0-9]{2}-'"
  check "030: an empty jar stores nothing" bash -c "! '$SECRET' cookie import --as LJ_E < '$TMP/empty.jar' 2>/dev/null && ! '$SECRET' has LJ_E"
  check "030: ASP.NET cookies without ASP.NET_SessionId: hint" bash -c "'$SECRET' cookie import --as LJ_H < '$TMP/aspx.jar' 2>&1 | grep -qF 'session cookie not on disk: capture it with the Safari extension'"
  check "030: import needs --as" bash -c "! '$SECRET' cookie import < '$FJAR' 2>/dev/null"
  check "030: import takes no value in argv (unknown argument)" bash -c "! '$SECRET' cookie import --as LJ_X SESSVAL-AAAA < '$FJAR' 2>/dev/null && ! '$SECRET' has LJ_X"

  # 031: merge
  JA="$TMP/ma.jar"; JB="$TMP/mb.jar"; JA2="$TMP/ma2.jar"; JC="$TMP/mc.jar"
  printf '# Netscape HTTP Cookie File\n#HttpOnly_.a.test\tTRUE\t/\tTRUE\t0\tsidA\tAVAL-1111\n.a.test\tTRUE\t/\tFALSE\t1900000000\tprefA\tAVAL-2222\n' > "$JA"
  printf '# Netscape HTTP Cookie File\n.b.test\tTRUE\t/\tFALSE\t1800000000\tprefB\tBVAL-3333\n' > "$JB"
  printf '# Netscape HTTP Cookie File\n.a.test\tTRUE\t/\tTRUE\t0\tsidA\tAVAL-9999\n' > "$JA2"
  printf '# Netscape HTTP Cookie File\n.c.test\tTRUE\t/\tFALSE\t0\tonlyC\tCVAL-4444\n' > "$JC"
  s cookie import --as MG_J < "$JA" >/dev/null 2>&1
  s cookie import --as MG_J < "$JB" >"$TMP/mg.out" 2>&1
  check "031: merge keeps the cookies of both domains" bash -c "out=\$('$SECRET' cookie ls --jar MG_J); [[ \$out == *sidA* && \$out == *prefA* && \$out == *prefB* ]]"
  check "031: merge keeps one header line" bash -c "[ \$('$SECRET' get MG_J | base64 -D | grep -c '^# Netscape HTTP Cookie File\$') = 1 ]"
  check "031: merge comment and expiry cover the merged set" bash -c "[ \"\$('$SECRET' note MG_J)\" = 'cookie jar b.test via safari extension, 3 cookies, session-only: sidA' ] && '$SECRET' ls -l | grep -E '^MG_J ' | grep -q ' 2027-01-15 '"
  s cookie import --as MG_J < "$JA2" >/dev/null 2>&1
  check "031: same key updated, no duplicate" bash -c "j=\$('$SECRET' get MG_J | base64 -D); [ \$(grep -c 'sidA' <<<\"\$j\") = 1 ] && grep -q AVAL-9999 <<<\"\$j\" && ! grep -q AVAL-1111 <<<\"\$j\" && grep -q prefB <<<\"\$j\""
  check "031: HttpOnly prefix does not split the key" bash -c "j=\$('$SECRET' get MG_J | base64 -D); ! grep -q '#HttpOnly_.a.test.*sidA' <<<\"\$j\" && [ \$(grep -c sidA <<<\"\$j\") = 1 ]"
  s cookie import --as MG_J --replace < "$JC" >/dev/null 2>&1
  check "031: --replace keeps only the last jar" bash -c "j=\$('$SECRET' get MG_J | base64 -D); grep -q onlyC <<<\"\$j\" && ! grep -q -e sidA -e prefB <<<\"\$j\""
  check "031: --replace recomputes the comment and drops the expiry" bash -c "[ \"\$('$SECRET' note MG_J)\" = 'cookie jar c.test via safari extension, 1 cookies, session' ] && ! '$SECRET' ls -l | grep -E '^MG_J ' | grep -qE '20[0-9]{2}-'"
  check "031: import prints no value" bash -c "! grep -q -e AVAL -e BVAL '$TMP/mg.out'"
  check "031: ls --jar after merge prints no values" bash -c "! '$SECRET' cookie ls --jar MG_J 2>&1 | grep -q -e AVAL -e BVAL -e CVAL"
  check "031: a new name is stored without a merge" bash -c "'$SECRET' cookie import --as MG_N < '$JA' >/dev/null 2>&1 && [ \"\$('$SECRET' get MG_N | base64 -D)\" = \"\$(cat '$JA')\" ]"

  # ls --jar
  check "030: ls --jar shows names, domains and flags" bash -c "out=\$('$SECRET' cookie ls --jar LJ_A); [[ \$out == *ASP.NET_SessionId* && \$out == *HttpOnly,Secure,session* && \$out == *2030-01-01* && \$out == *shop.test* ]]"
  check "030: ls --jar prints no values" bash -c "! '$SECRET' cookie ls --jar LJ_A 2>&1 | grep -q -e SESSVAL -e PREFVAL"
  check "030: ls --jar of a missing secret fails" bash -c "! '$SECRET' cookie ls --jar LJ_NOPE 2>/dev/null"

  # run --cookie-jar: a fake command that looks at the jar file
  cat > "$TMP/jarcmd.sh" <<'SH'
#!/bin/bash
printf '%s' "$SECRET_COOKIE_JAR" > "$JAR_PATH_OUT"
stat -f %Lp "$SECRET_COOKIE_JAR" > "$JAR_MODE_OUT"
cat "$SECRET_COOKIE_JAR"
if [ -n "${JAR_APPEND:-}" ]; then printf '.shop.test\tTRUE\t/\tFALSE\t0\tnewc\tNEWVAL-CCCC\n' >> "$SECRET_COOKIE_JAR"; fi
if [ -n "${JAR_REWRITE:-}" ]; then { echo '# rewritten header'; grep -v '^# Netscape' "$SECRET_COOKIE_JAR"; } > "$SECRET_COOKIE_JAR.t"; cat "$SECRET_COOKIE_JAR.t" > "$SECRET_COOKIE_JAR"; rm -f "$SECRET_COOKIE_JAR.t"; fi
exit "${JAR_RC:-0}"
SH
  chmod +x "$TMP/jarcmd.sh"
  export JAR_PATH_OUT="$TMP/jar.path" JAR_MODE_OUT="$TMP/jar.mode"
  out="$(s run --cookie-jar LJ_A -- "$TMP/jarcmd.sh" 2>/dev/null)"
  check "030: run --cookie-jar gives the cmd the jar in a file" bash -c "[[ '$out' == *SESSVAL-AAAA* && '$out' == *PREFVAL-BBBB* ]]"
  check "030: the jar file has mode 600" test "$(cat "$TMP/jar.mode")" = 600
  check "030: the jar file is deleted after cmd" bash -c "p=\$(cat '$TMP/jar.path'); [ -n \"\$p\" ] && [ ! -e \"\$p\" ]"
  s run --cookie-jar LJ_A -- sh -c 'exit 5' >/dev/null 2>&1; rc=$?
  check "030: the exit code of cmd is kept" test "$rc" = 5
  ( s run --cookie-jar LJ_A -- sh -c 'printf %s "$SECRET_COOKIE_JAR" > "$JAR_PATH_OUT"; kill -TERM $PPID; sleep 5' >/dev/null 2>&1 ) 
  check "030: the jar file is deleted on a signal" bash -c "p=\$(cat '$TMP/jar.path'); [ -n \"\$p\" ] && [ ! -e \"\$p\" ]"
  out="$(s run --mask --cookie-jar LJ_A -- "$TMP/jarcmd.sh" 2>&1)"
  check "030: mask covers each cookie value of the jar" bash -c "[[ '$out' != *SESSVAL-AAAA* && '$out' != *PREFVAL-BBBB* && '$out' == *'ASP.NET_SessionId'* ]]"
  s run --mask --cookie-jar LJ_A --update -- "$TMP/jarcmd.sh" >/dev/null 2>&1
  b64_before="$(s get LJ_A)"
  check "030: --update without a change keeps the secret" test "$(s get LJ_A)" = "$b64_before"
  JAR_REWRITE=1 s run --cookie-jar LJ_A --update -- "$TMP/jarcmd.sh" >/dev/null 2>&1
  check "030: --update: only a changed header keeps the secret" test "$(s get LJ_A)" = "$b64_before"
  JAR_APPEND=1 s run --mask --cookie-jar LJ_A --update -- "$TMP/jarcmd.sh" >/dev/null 2>&1
  check "030: --update saves a changed jar back" bash -c "'$SECRET' get LJ_A | base64 -D | grep -q NEWVAL-CCCC"
  check "030: --update: the saved jar is listed" bash -c "'$SECRET' cookie ls --jar LJ_A | grep -q '^newc '"
  check "030: --update keeps the comment" test "$(s note LJ_A)" = "cookie jar shop.test via safari extension, 3 cookies, session-only: ASP.NET_SessionId,isEmp"
  check "030: --update keeps the expiry" bash -c "'$SECRET' ls -l | grep -E '^LJ_A ' | grep -q ' 2030-01-01 '"
  b64_u="$(s get LJ_A)"
  s run --cookie-jar LJ_A -- true >/dev/null 2>&1
  check "030: without --update the secret is not changed" test "$(s get LJ_A)" = "$b64_u"
  # 057: another command changes the jar while CMD runs
  jar57() { printf '# Netscape HTTP Cookie File\n'; for c in "$@"; do printf '.shop.test\tTRUE\t/\tFALSE\t0\t%s\t%s\n' "${c%%=*}" "${c#*=}"; done; }
  jar57 keep=k1 mine=m1 other=o1 gone=g1 theirs=t1 | base64 | tr -d '\n' | s set J_57 2>/dev/null
  jar57 keep=k1 mine=m2 other=o1 fresh=f1 theirs=t1 > "$TMP/j57.cmd"
  jar57 keep=k1 mine=m1 other=o2 gone=g1 added=a1 | base64 | tr -d '\n' > "$TMP/j57.now"
  s run --cookie-jar J_57 --update -- bash -c 'cat "$1" > "$SECRET_COOKIE_JAR"; "$3" set J_57 < "$2"' _ "$TMP/j57.cmd" "$TMP/j57.now" "$SECRET" >/dev/null 2>&1
  out="$(s get J_57 | base64 -D | awk -F'\t' 'NF == 7 { print $6 "=" $7 }' | sort | tr '\n' ' ')"
  check "057: --update: both commands keep their changes" test "$out" = 'added=a1 fresh=f1 keep=k1 mine=m2 other=o2 '
  check "030: --update needs --cookie-jar" bash -c "! '$SECRET' run --update LJ_A -- true 2>/dev/null"
  check "030: --cookie-jar of a missing secret fails" bash -c "! '$SECRET' run --cookie-jar LJ_NOPE -- true 2>/dev/null"
  check "030: --cookie-jar with a secret: both in one run" test "$(s run --mask --cookie-jar LJ_A T_B -- sh -c 'test -f "$SECRET_COOKIE_JAR" && echo "$T_B"' 2>/dev/null)" = '***'
  check "030: run --cookie-jar is logged with the name" bash -c "tail -1 '$SECRET_LOG' | grep -q \$'\\trun\\t' && tail -1 '$SECRET_LOG' | grep -q LJ_A"
  check "030: log has no cookie value" bash -c "! grep -q -e SESSVAL -e PREFVAL -e NEWVAL '$SECRET_LOG'"

  # short values are not masked (FR-012)
  printf '%s' 0 | s set SH_ZERO 2>/dev/null
  printf '%s' 302 | s set SH_302 2>/dev/null
  printf '%s' abc | s set SH_ABC 2>/dev/null
  err="$TMP/short.err"
  check "030: mask: a value of 1 character is not masked" test "$(s run --mask SH_ZERO -- sh -c 'echo "code 302 ok"' 2>"$err")" = 'code 302 ok'
  check "030: mask: warning names the secret, once" bash -c "[ \"\$(grep -c 'mask skipped for short value SH_ZERO' '$err')\" = 1 ]"
  check "030: mask: an all-digit value of 3 characters is not masked" test "$(s run --mask SH_302 -- sh -c 'echo "got 302"' 2>/dev/null)" = 'got 302'
  check "030: mask: a value of 3 characters is not masked" test "$(s run --mask SH_ABC -- sh -c 'echo "abc"' 2>/dev/null)" = abc
  check "030: mask: a value of 4 characters is masked" bash -c "printf %s abcd | '$SECRET' set SH_ABCD 2>/dev/null; [ \"\$('$SECRET' run --mask SH_ABCD -- sh -c 'echo xabcdx' 2>/dev/null)\" = 'x***x' ]"
  check "030: the short cookie isEmp=0 is not masked, the warning names it" bash -c "out=\$('$SECRET' run --mask --cookie-jar LJ_A -- sh -c 'echo \"302 \$(grep -c isEmp \"\$SECRET_COOKIE_JAR\")\"' 2>'$TMP/iemp.err'); [ \"\$out\" = '302 1' ] && grep -q 'mask skipped for short value isEmp' '$TMP/iemp.err'"
  check "030: without --mask no warning" bash -c "! '$SECRET' run SH_ZERO -- true 2>&1 | grep -q 'mask skipped'"
  rm -f "$TMP/session.jar"

  # hook: nobody reads the jar file
  check "030: hook blocks: cat \$SECRET_COOKIE_JAR" bash -c "$(declare -f hook); HOOK='$HOOK'; hook 'cat \"\$SECRET_COOKIE_JAR\"'; [ \$? -eq 2 ]"
  check "030: hook blocks: head \${SECRET_COOKIE_JAR}" bash -c "$(declare -f hook); HOOK='$HOOK'; hook 'head -3 \${SECRET_COOKIE_JAR}'; [ \$? -eq 2 ]"
  check "030: hook blocks: cp to another file" bash -c "$(declare -f hook); HOOK='$HOOK'; hook 'cp \$SECRET_COOKIE_JAR /tmp/x'; [ \$? -eq 2 ]"
  check "030: hook blocks: tail in secret run" bash -c "$(declare -f hook); HOOK='$HOOK'; hook 'secret run --cookie-jar J -- tail \$SECRET_COOKIE_JAR'; [ \$? -eq 2 ]"
  check "030: hook blocks: less in sh -c" bash -c "$(declare -f hook); HOOK='$HOOK'; hook 'secret run --cookie-jar J -- sh -c \"less \$SECRET_COOKIE_JAR\"'; [ \$? -eq 2 ]"
  check "030: hook blocks: a jar temp path" bash -c "$(declare -f hook); HOOK='$HOOK'; hook 'cat /tmp/secret-jar.AbC123'; [ \$? -eq 2 ]"
  check "030: hook blocks: redirect from the jar" bash -c "$(declare -f hook); HOOK='$HOOK'; hook 'while read l; do echo \$l; done < \"\$SECRET_COOKIE_JAR\"'; [ \$? -eq 2 ]"
  check "030: hook passes: curl -b \$SECRET_COOKIE_JAR" bash -c "$(declare -f hook); HOOK='$HOOK'; hook 'secret run --mask --cookie-jar J --update -- curl -s -b \"\$SECRET_COOKIE_JAR\" -c \"\$SECRET_COOKIE_JAR\" https://shop.test/'"
  check "030: hook passes: curl with words like cat/cut in the URL" bash -c "$(declare -f hook); HOOK='$HOOK'; hook 'secret run --cookie-jar J -- curl -s -b \"\$SECRET_COOKIE_JAR\" https://shop.test/cat/cut | grep ok; echo SECRET_COOKIE_JAR'"
  check "030: hook passes: grep of a file, jar used by curl" bash -c "$(declare -f hook); HOOK='$HOOK'; hook 'grep foo notes.txt; curl -b \"\$SECRET_COOKIE_JAR\" https://shop.test/'"
  check "030: hook passes: cookie import and ls --jar" bash -c "$(declare -f hook); HOOK='$HOOK'; hook 'secret cookie import --as J < jar.txt && secret cookie ls --jar J'"
  unset JAR_PATH_OUT JAR_MODE_OUT
}

# --- 047: cookie orca with a stub of orca (it logs argv, keeps a copy of the cookie file and its mode)
{
  OD="$TMP/orca"; mkdir -p "$OD"
  cat > "$OD/orca" <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >> "$ORCA_LOG"
case "$1 $2" in
  "tab create") echo '{"ok":true,"result":{"browserPageId":"page-1"}}' ;;
  "exec --page")
    [ "${ORCA_FAIL:-}" = exec ] && { echo '{"ok":false,"error":{"code":"browser_error"}}'; exit 1; }
    f="${5##* }"; cp "$f" "$ORCA_COPY"; stat -f %Lp "$f" > "$ORCA_COPY.mode"; stat -f %Lp "$(dirname "$f")" > "$ORCA_COPY.dmode"
    echo '{"ok":true,"result":{"set":true}}' ;;
  *) echo '{"ok":true,"result":{}}' ;;
esac
EOF
  chmod +x "$OD/orca"
  mkdir -p "$OD/Safari.app/Contents"
  plutil -create xml1 "$OD/Safari.app/Contents/Info.plist"
  plutil -insert CFBundleShortVersionString -string 27.2.1 "$OD/Safari.app/Contents/Info.plist"
  printf '# Netscape HTTP Cookie File\n#HttpOnly_.shop.test\tTRUE\t/\tTRUE\t1893456000\tcf_clearance\tCFVAL-5555\n#HttpOnly_www.shop.test\tFALSE\t/\tTRUE\t0\tsid\tSIDVAL-6666\n.shop.test\tTRUE\t/\tFALSE\t0\tpref\tPREFVAL-7777\n' > "$OD/cf.jar"
  s cookie import --as OR_CF < "$OD/cf.jar" >/dev/null 2>&1
  echo plain-orca-value | s set -c 'not a jar' OR_PLAIN 2>/dev/null
  orc() { rm -f "$OD/log" "$OD/copy"*; ORCA_LOG="$OD/log" ORCA_COPY="$OD/copy" SECRET_ORCA="$OD/orca" SECRET_SAFARI_APP="$OD/Safari.app" "$SECRET" cookie orca "$@"; }
  orc OR_CF > "$OD/out" 2>&1; rc=$?
  check "047: orca: exit 0 and a summary line" bash -c "[ $rc = 0 ] && grep -qx 'orca: OR_CF, 3 cookies to page page-1' '$OD/out'"
  check "047: orca: a new tab on the shortest domain" grep -qx 'tab create --url https://shop.test/ --json' "$OD/log"
  check "047: orca: cookies go from a file, by page" grep -qE '^exec --page page-1 --command cookies set --curl /.*/secret-orca\.[A-Za-z0-9]+/cookies\.json --json$' "$OD/log"
  check "047: orca: the file is 0600 in a 0700 folder" bash -c "[ \$(cat '$OD/copy.mode') = 600 ] && [ \$(cat '$OD/copy.dmode') = 700 ]"
  check "047: orca: the folder is gone after the run" bash -c "d=\$(sed -n 's/.*--curl \\(.*\\)\\/cookies.json.*/\\1/p' '$OD/log'); [ -n \"\$d\" ] && [ ! -e \"\$d\" ]"
  check "047: orca: the file has each cookie with its attributes" test -s "$OD/copy"
  check "047: orca: each cookie keeps its attributes in the file" perl -MJSON::PP -0777 -ne 'my %c = map { $_->{name} => $_ } @{decode_json($_)}; exit !($c{cf_clearance}{value} eq "CFVAL-5555" && $c{cf_clearance}{httpOnly} && $c{cf_clearance}{secure} && $c{cf_clearance}{expires} == 1893456000 && $c{cf_clearance}{domain} eq ".shop.test" && $c{sid}{domain} eq "www.shop.test" && !exists $c{sid}{expires} && !$c{pref}{httpOnly} && $c{pref}{value} eq "PREFVAL-7777")' "$OD/copy"
  check "047: orca: no value in argv or the output" bash -c "! grep -q -e CFVAL -e SIDVAL -e PREFVAL '$OD/log' '$OD/out'"
  check "047: orca: cf_clearance gives the Safari User-Agent" grep -qF 'set headers --page page-1 --headers {"User-Agent":"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Safari/605.1.15"} --json' "$OD/log"
  check "047: orca: the page loads again at the end" bash -c "tail -1 '$OD/log' | grep -qx 'reload --page page-1 --json'"
  check "047: orca: the note about HttpOnly and session cookies" grep -qF 'without HttpOnly, as session cookies' "$OD/out"
  check "047: orca: audit line" bash -c "tail -1 '$SECRET_LOG' | grep -q 'OR_CF' && tail -1 '$SECRET_LOG' | grep -q orca"
  orc OR_CF --ua keep >/dev/null 2>&1
  check "047: orca: --ua keep sets no header" bash -c "! grep -q 'set headers' '$OD/log'"
  orc OR_CF --ua 'Shop/1.0' >/dev/null 2>&1
  check "047: orca: --ua STRING" grep -qF -e '--headers {"User-Agent":"Shop/1.0"}' "$OD/log"
  orc OR_CF --page abc-123 >/dev/null 2>&1
  check "047: orca: --page uses that tab" bash -c "! grep -q 'tab create' '$OD/log' && grep -q '^exec --page abc-123 ' '$OD/log'"
  check "047: orca: a bad page ID is refused" bash -c "! ORCA_LOG='$OD/log2' SECRET_ORCA='$OD/orca' '$SECRET' cookie orca OR_CF --page 'a;b' 2>/dev/null && [ ! -e '$OD/log2' ]"
  orc LJ_A >/dev/null 2>&1
  check "047: orca: a jar without cf_clearance sets no header" bash -c "grep -q '^exec ' '$OD/log' && ! grep -q 'set headers' '$OD/log'"
  orc OR_PLAIN > "$OD/out" 2>&1; rc=$?
  check "047: orca: a secret that is not a jar is refused, Orca gets nothing" bash -c "[ $rc != 0 ] && grep -q 'secret cookie pull DOMAIN --all' '$OD/out' && [ ! -e '$OD/log' ]"
  ORCA_FAIL=exec orc OR_CF > "$OD/out" 2>&1; rc=$?
  check "047: orca: a failed load exits non-zero and removes the folder" bash -c "[ $rc != 0 ] && d=\$(sed -n 's/.*--curl \\(.*\\)\\/cookies.json.*/\\1/p' '$OD/log'); [ -n \"\$d\" ] && [ ! -e \"\$d\" ] && grep -q 'Orca did not take the cookies' '$OD/out'"
  n0=$(wc -l < "$SECRET_LOG")
  out="$(SECRET_ORCA="$OD/none" "$SECRET" cookie orca OR_CF 2>&1)"; rc=$?
  check "047: orca: no Orca stops before the read" bash -c "[ $rc != 0 ] && [[ '$out' == *'orca not found'* ]] && [ \$(wc -l < '$SECRET_LOG') = $n0 ]"
  orca_hb() { hook "$1"; [ $? -eq 2 ]; }
  for c in 'orca cookie get --json' 'orca cookie get --url https://shop.test/' 'orca exec --command "cookies"' "orca exec --page p --command 'cookies get'" \
           'orca eval --expression "document.cookie"' "orca eval --expression \"document['cookie']\"" 'orca exec --command "eval document.cookie"'; do
    check "047: hook blocks: $c" orca_hb "$c"
  done
  for c in 'orca exec --page p --command "cookies set --curl /tmp/f.json"' 'orca exec --command "cookies clear"' \
           'orca goto --url https://shop.test/' 'secret cookie orca SHOP_COOKIES --ua keep'; do
    check "047: hook passes: $c" hook "$c"
  done
}

# --- 050: secret safari and cookie pull --tab. The stub puts a fake Safari and a fake page before the
# real script, so the real code runs and no Apple event goes out.
{
  SF="$TMP/safari050"; mkdir -p "$SF"
  cat > "$SF/mock.js" <<'EOF'
ObjC.import("Foundation");
function save(name, o) { $(JSON.stringify(o)).writeToFileAtomicallyEncodingError(M.dir + "/" + name, true, 4, null); }
class HTMLInputElement {
  constructor(o) { Object.assign(this, { type: "password", rects: 1, events: [] }, o); this._v = ""; }
  get value() { return this._v; }
  set value(v) { this._v = v; }
  getClientRects() { return Array(this.rects); }
  focus() {}
  dispatchEvent(e) { this.events.push(e.type); save("field", { id: this.id, value: this._v, events: this.events }); }
}
class HTMLTextAreaElement {}
class Event { constructor(t) { this.type = t; } }
class URL {
  constructor(p, base) {
    const s = p.includes("other-origin") ? "https://other.test/" : /^https?:/.test(p) ? p : base + p;
    const m = /^(https?:\/\/[^\/]+)([^?#]*)/.exec(s);
    this.href = s; this.origin = m[1]; this.pathname = m[2];
  }
}
class XMLHttpRequest {
  open(m, u, a) { this.r = { method: m, url: u, async: a, headers: {} }; }
  setRequestHeader(n, v) { this.r.headers[n] = v; }
  send(b) {
    this.r.body = b; save("request", this.r);
    if (M.fail) throw new Error("NetworkError");
    this.status = M.status || 200; this.responseText = "tëxt answer\n"; this.responseURL = M.to || this.r.url;
  }
}
function runInPage(code, tab) {
  const u = new URL(M.moved && code.includes('"mode":"fill"') ? "https://evil.test/" : tab.u);
  const host = u.origin.replace(/^https?:\/\//, "");
  const location = { host: host, hostname: host.replace(/:\d+$/, ""), protocol: u.origin.split("//")[0], origin: u.origin };
  const fields = (M.fields || [{ id: "pw" }]).map((f) => new HTMLInputElement(f));
  const document = {
    cookie: M.cookie || "",
    querySelectorAll: (q) => {
      if (q === "[[") throw new Error("css");
      return q[0] === "#" ? fields.filter((f) => "#" + f.id === q) : fields.filter((f) => f.type === "password");
    }
  };
  const env = { location, document, URL, XMLHttpRequest, HTMLInputElement, HTMLTextAreaElement, Event };
  return new Function(...Object.keys(env), "return " + code)(...Object.values(env));
}
function fail(text, n) { const e = new Error(text); e.errorNumber = n; throw e; }
const FakeApp = () => ({
  running: () => !M.norun,
  windows: () => [{ currentTab: () => ({ index: () => 2 }), tabs: () => M.tabs.map((u, i) => ({ u: u, url: () => u, index: () => i + 1 })) }],
  doJavaScript: (code, o) => {
    if (M.off) fail("You must enable 'Allow JavaScript from Apple Events' in the Developer section of Safari Settings to use 'do JavaScript'.", 8);
    if (M.denied) fail("Not authorized to send Apple events to Safari.", -1743);
    save("tab", o.in.u);
    return runInPage(code, o.in);
  }
});
EOF
  cat > "$SF/osa" <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >> "$SF_DIR/argv"
# Application cannot be replaced in osascript: change its name in the script. A script that still
# has the name does not run, so the real Safari stays out of the tests.
real="$(cat | sed 's/Application("Safari")/FakeApp("Safari")/')"
case "$real" in *Application*) exit 1 ;; *'FakeApp("Safari")'*) ;; *) exit 1 ;; esac
{ printf 'const M = %s; M.dir = "%s";\n' "$SF_PAGE" "$SF_DIR"; cat "$SF_DIR/mock.js"; printf '%s\n' "$real"; } | /usr/bin/osascript -l JavaScript -
EOF
  chmod +x "$SF/osa"
  SF_TABS='"tabs":["https://shop.test.evil.test/","https://shop.test/login?a=1","https://www.shop.test/"]'
  # sf PAGE ARGS...: PAGE is JSON for the fake Safari, a later key wins
  sf() { local p="$1"; shift; rm -f "$SF/field" "$SF/request" "$SF/tab" "$SF/argv"; SF_DIR="$SF" SF_PAGE="{$SF_TABS$p}" SECRET_SAFARI_OSA="$SF/osa" SECRET_CONFIRM="${SF_CONFIRM:-yes}" "$SECRET" "$@" > "$SF/out" 2> "$SF/err"; }
  SFV='p"a\s</script>$`-8841'
  printf '%s' "$SFV" | s set SF_PW 2>/dev/null
  export SFV SF
  sf '' safari fill SF_PW --site Shop.test; rc=$?
  check "050: fill: the field has the exact value and the page gets the events" perl -MJSON::PP -MEncode -0777 -e 'open my $f, "<", "$ENV{SF}/field" or exit 1; my $d = decode_json(<$f>); exit !($d->{value} eq decode("UTF-8", $ENV{SFV}) && "@{$d->{events}}" eq "input change")'
  check "050: fill: the exact host, not a similar one" grep -qF '"https://shop.test/login?a=1"' "$SF/tab"
  check "050: fill: no value in argv or the output" bash -c "[ $rc = 0 ] && ! grep -q 8841 '$SF/argv' '$SF/out' '$SF/err' && [ ! -s '$SF/out' ]"
  check "050: fill: the log has the secret and the site" bash -c "tail -1 '$SECRET_LOG' | cut -f2,4,5 | grep -qx 'safari	SF_PW	fill shop.test'"
  n0=$(wc -l < "$SECRET_LOG")
  # sf_no NAME TEXT PAGE ARGS...: fails with TEXT, fills nothing, sends nothing, reads no secret
  sf_no() {
    local name="$1" text="$2" p="$3" rc; shift 3
    sf "$p" "$@"; rc=$?
    if [ $rc -ne 0 ] && grep -qF -- "$text" "$SF/err" && [ ! -e "$SF/field" ] && [ ! -e "$SF/request" ] && [ "$(wc -l < "$SECRET_LOG")" = "$n0" ]; then ok "$name"; else bad "$name"; fi
  }
  SF_CONFIRM=no sf_no "050: fill: no confirm, no value" "not confirmed" '' safari fill SF_PW --site shop.test
  sf_no "050: fill: no tab of the host" "no tab of https://a.shop.test" '' safari fill SF_PW --site a.shop.test
  sf_no "050: fill: Safari does not run" "no tab of" ',"norun":1' safari fill SF_PW --site shop.test
  sf_no "050: fill: http is refused" "is not on https" ',"tabs":["http://shop.test/","x"]' safari fill SF_PW --site shop.test
  sf_no "050: fill: a hidden field does not count" "no visible field" ',"fields":[{"rects":0}]' safari fill SF_PW --site shop.test
  sf_no "050: fill: several fields need --field" "several fields" ',"fields":[{"id":"a"},{"id":"b"}]' safari fill SF_PW --site shop.test
  sf_no "050: fill: a bad selector" "bad CSS" '' safari fill SF_PW --site shop.test --field '[['
  sf_no "050: fill: a checkbox is not a field" "no visible field" ',"fields":[{"id":"c","type":"checkbox"}]' safari fill SF_PW --site shop.test --field '#c'
  sf_no "050: fill: the setting is off" "JavaScript from Apple Events is off" ',"off":1' safari fill SF_PW --site shop.test
  sf_no "050: fill: macOS refuses the automation" "Privacy & Security > Automation" ',"denied":1' safari fill SF_PW --site shop.test
  sf_no "056: fill: an unknown option" "unknown option --nope" '' safari fill --nope SF_PW --site shop.test
  # answers of osascript that the fake Safari does not give
  sf_says() {
    local name="$1" out
    printf '#!/bin/bash\ncat >/dev/null\nprintf "%%s" %q\n[ %q != fail ]\n' "$2" "$2" > "$SF/osa-err"; chmod +x "$SF/osa-err"
    if out="$(SECRET_SAFARI_OSA="$SF/osa-err" SECRET_CONFIRM=yes "$SECRET" safari fill SF_PW --site shop.test 2>&1)"; then bad "$name"; return; fi
    if [[ "$out" == *"$3"* && "$out" != *8841* ]]; then ok "$name"; else bad "$name"; fi
  }
  sf_says "056: fill: osascript fails" fail "osascript failed"
  sf_says "056: fill: Safari gives no JSON" "no json" "no answer from the page"
  sf_says "056: fill: Safari is late" '{"e":"apple","n":-1712}' "no answer from Safari in time"
  sf_says "056: fill: another error of Safari" '{"e":"apple","n":5}' "did not run the script (error 5)"
  sf_says "056: fill: the field refuses the value" '{"e":"refused"}' "did not take the value"
  n0=$(wc -l < "$SECRET_LOG")
  sf_no "050: fill: SITE is a host" "SITE is a host" '' safari fill SF_PW --site https://shop.test/
  sf_no "050: fill: an unknown secret" "not found: SF_NOPE" '' safari fill SF_NOPE --site shop.test
  sf ',"moved":1' safari fill SF_PW --site shop.test; rc=$?
  check "050: fill: a tab that moved gets no value" bash -c "[ $rc -ne 0 ] && [ ! -e '$SF/field' ] && grep -q 'nothing done' '$SF/err'"
  sf ',"fields":[{"id":"a"},{"id":"tok","type":"text"}]' safari fill SF_PW --site shop.test --field '#tok'
  check "050: fill: --field picks a text field" grep -q '"id":"tok"' "$SF/field"
  sf ',"tabs":["http://localhost:8080/","x"]' safari fill SF_PW --site localhost:8080
  check "050: fill: localhost with http and a port" test -e "$SF/field"

  sf_req() { perl -MJSON::PP -0777 -e 'open my $f, "<", "$ENV{SF}/request" or exit 1; my $d = decode_json(<$f>); '"$1"; }
  sf '' safari fetch --site shop.test '/api/orders?key=q-77'; rc=$?
  check "050: fetch: the body on stdout, the status on stderr" bash -c "[ $rc = 0 ] && [ \"\$(cat '$SF/out')\" = 'tëxt answer' ] && grep -qx 'safari: HTTP 200' '$SF/err'"
  check "050: fetch: GET to the site, synchronous" sf_req 'exit !($d->{method} eq "GET" && $d->{url} eq "https://shop.test/api/orders?key=q-77" && !$d->{async} && !defined $d->{body})'
  check "050: fetch: the log has no query" bash -c "tail -1 '$SECRET_LOG' | cut -f2,4,5 | grep -qx 'safari	-	GET shop.test/api/orders'"
  printf '{"a":"é"}' | sf '' safari fetch --site shop.test -H 'Content-Type: application/json' -H 'X-Csrf: a:b' --data-stdin /api/orders
  check "050: fetch: a body means POST, headers go along" sf_req 'exit !($d->{method} eq "POST" && $d->{body} eq "{\"a\":\"\x{e9}\"}" && $d->{headers}{"Content-Type"} eq "application/json" && $d->{headers}{"X-Csrf"} eq "a:b")'
  printf 'a\n\n' | sf '' safari fetch --site shop.test --data-stdin /api/orders
  check "057: fetch: the line breaks at the end stay" sf_req 'exit !($d->{body} eq "a\n\n")'
  sf ',"status":403' safari fetch --site shop.test /api; rc=$?
  check "050: fetch: 403 gives the body and exit 1" bash -c "[ $rc = 1 ] && [ -s '$SF/out' ] && grep -q 'HTTP 403' '$SF/err'"
  sf ',"to":"https://shop.test/login?next=1"' safari fetch --site shop.test /api
  check "050: fetch: a redirect is shown" grep -qx 'safari: HTTP 200, redirected to /login' "$SF/err"
  sf '' safari fetch --site shop.test /other-origin; rc=$?
  check "050: fetch: another origin gets no request" bash -c "[ $rc -ne 0 ] && [ ! -e '$SF/request' ] && grep -q 'another site' '$SF/err'"
  sf ',"fail":1' safari fetch --site shop.test /api; rc=$?
  check "050: fetch: a network error fails" bash -c "[ $rc -ne 0 ] && grep -q 'the request failed' '$SF/err'"
  n0=$(wc -l < "$SECRET_LOG")
  SF_CONFIRM=no sf_no "050: fetch: no confirm, no request" "not confirmed" '' safari fetch --site shop.test /api
  sf_no "050: fetch: // is refused" "one /" '' safari fetch --site shop.test //evil.test/
  sf_no "050: fetch: a backslash after / is refused" "one /" '' safari fetch --site shop.test '/\evil.test/'
  sf_no "050: fetch: a line break in a header is refused" "bad header" '' safari fetch --site shop.test -H $'A: b\nC: d' /api
  sf_no "050: fetch: a bad method is refused" "bad method" '' safari fetch --site shop.test -X TRACE /api

  # the cookies helper is a stub: its jar has one persistent cookie
  printf '#!/bin/bash\n[ "$1 $2" = "jar shop.test" ] || exit 64\nprintf "# Netscape HTTP Cookie File\\n#HttpOnly_.shop.test\\tTRUE\\t/\\tTRUE\\t1893456000\\tkeep\\tDISKVAL\\n"\n' > "$SF/cookies"
  chmod +x "$SF/cookies"
  SECRET_COOKIES_HELPER="$SF/cookies" sf ',"cookie":"keep=TABVAL; sess=a=b-551; empty="' cookie pull shop.test --all --tab --as SF_JAR; rc=$?
  s get SF_JAR | perl -MMIME::Base64 -0777 -ne 'print decode_base64($_)' > "$SF/jar"
  check "050: pull --tab: the session cookie of the tab is in the jar" grep -qx 'shop.test	FALSE	/	TRUE	0	sess	a=b-551' "$SF/jar"
  check "050: pull --tab: the row of the file wins" bash -c "grep -q DISKVAL '$SF/jar' && ! grep -q TABVAL '$SF/jar'"
  check "050: pull --tab: the note, no values" bash -c "[ $rc = 0 ] && grep -q '2 more cookies from the tab of shop.test; HttpOnly' '$SF/err' && ! grep -q -e 551 -e DISKVAL '$SF/err' '$SF/out' '$SF/argv'"
  check "050: pull --tab needs --all" bash -c "'$SECRET' cookie pull shop.test sess --tab --as SF_X 2>&1 | grep -q 'needs --all'"

  sf_hb() { hook "$1"; [ $? -eq 2 ]; }
  for c in "osascript -e 'tell application \"Safari\" to do JavaScript \"document.cookie\" in document 1'" \
           "osascript -l JavaScript -e 'Application(\"Safari\").doJavaScript(\"localStorage.x\")'" \
           $'/usr/bin/osascript <<E\ntell application "Safari"\ndo JavaScript "document.querySelector(\'#pw\').value" in document 1\nend tell\nE' \
           "defaults write com.apple.Safari AllowJavaScriptFromAppleEvents -bool true" \
           "SECRET_SAFARI_OSA=/tmp/x secret safari fill A --site b.test"; do
    check "050: hook blocks: ${c:0:60}" sf_hb "$c"
  done
  for c in "osascript -e 'tell application \"Safari\" to do JavaScript \"document.title\" in document 1'" \
           "osascript -e 'tell application \"Safari\" to do JavaScript \"q.value = 1\" in document 1'" \
           "osascript -e 'display dialog \"a.value\"'" "secret safari fill SHOP_KEY --site shop.example" \
           "defaults read com.apple.Safari AllowJavaScriptFromAppleEvents"; do
    check "050: hook passes: ${c:0:60}" hook "$c"
  done
}

finish
