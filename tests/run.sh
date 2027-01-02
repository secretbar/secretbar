#!/bin/bash
# All tests: builds the test helpers once, then runs the files of tests/parts at the same time.
#   tests/run.sh           all files
#   tests/run.sh store     only tests/parts/store.sh
# The output of each file is printed in one piece. The exit code is 1 when a check fails, when a file
# stops early, or when something that can be built here does not build.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
broken=0

have_swift=0; ! swiftc --version >/dev/null 2>&1 || have_swift=1
have_xcode=0; ! xcodebuild -version >/dev/null 2>&1 || have_xcode=1

# 056: the tests must not change the files of the real install. access.log, agent.log and names are
# not in the list: the user can work with secret during the tests.
real_state() { ( cd "$HOME/.local/state/secret" 2>/dev/null && stat -f '%N %i %z %m' passwords store bridge.json touchid-ok 2>/dev/null ); }
state0="$(real_state)"

# A build error is a failure. Before 053 it only skipped the checks, and the result was green.
build() {
  local name="$1"; shift
  if "$@" > "$OUT/build-$name.log" 2>&1; then return; fi
  echo "FAIL  build: $name"; sed 's/^/      /' "$OUT/build-$name.log"
  : > "$OUT/broken-$name"
}
if [ $have_swift -eq 1 ]; then
  for h in store cookies bridge passwords; do build "$h" "$ROOT/helper/$h/build.sh" Test "$ROOT/build/test" & done
  build secret-auth swiftc -swift-version 5 -typecheck -D SECRET_TEST "$ROOT/helper/secret-auth.swift" &
  wait
fi
if [ $have_xcode -eq 1 ] && { [ ! -x "$ROOT/build/SecretBar.app/Contents/MacOS/SecretBar" ] \
    || [ "$(cat "$ROOT/build/SecretBar.src-sha256" 2>/dev/null)" != "$("$ROOT/app/build.sh" --hash)" ]; }; then
  build SecretBar "$ROOT/app/build.sh" "$ROOT/build"
fi
for f in "$OUT"/broken-*; do [ ! -e "$f" ] || broken=$((broken + 1)); done

echo "builds done after $SECONDS s"

parts=()
if [ $# -gt 0 ]; then
  for p in "$@"; do
    [ -f "$ROOT/tests/parts/$p.sh" ] || { echo "no such file: tests/parts/$p.sh" >&2; exit 64; }
    parts+=("$p")
  done
else
  for f in "$ROOT"/tests/parts/*.sh; do p="${f##*/}"; parts+=("${p%.sh}"); done
fi
# All processes below PID, the lowest first.
below() { local c; for c in $(pgrep -P "$1"); do below "$c"; echo "$c"; done; }
# A file that hangs shows its processes and ends. Else CI stops the job after 30 minutes with an
# empty log (055). The values in the tests are fictional, so the arguments can be shown.
limit="${TEST_LIMIT:-600}"
run_part() {
  local pid t=0 all
  bash "$ROOT/tests/parts/$1.sh" > "$OUT/$1.log" 2>&1 &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$t" -ge "$limit" ]; then
      all="$(below "$pid") $pid"
      { echo "FAIL  $1.sh: no end after $limit s. Its processes:"
        # shellcheck disable=SC2086
        ps -o pid,ppid,etime,stat,wchan,command -p "$(echo $all | tr ' ' ',')" | cut -c1-240
        for c in $all; do lsof -a -p "$c" -d 0-9 2>/dev/null | cut -c1-160; done
      } > "$OUT/$1.hang"
      # shellcheck disable=SC2086
      kill -9 $all 2>/dev/null
      break
    fi
    sleep 1; t=$((t + 1))
  done
  wait "$pid" 2>/dev/null
  [ ! -e "$OUT/$1.hang" ] || cat "$OUT/$1.hang" >> "$OUT/$1.log"
}
for p in "${parts[@]}"; do run_part "$p" & done
wait

pass=0; fail=0
for p in "${parts[@]}"; do
  echo "== $p"; cat "$OUT/$p.log"
  last="$(tail -1 "$OUT/$p.log")"
  if [[ "$last" =~ ^passed:\ ([0-9]+),\ failed:\ ([0-9]+)$ ]]; then
    pass=$((pass + BASH_REMATCH[1])); fail=$((fail + BASH_REMATCH[2]))
  else
    echo "FAIL  $p.sh stopped before its end"; broken=$((broken + 1))
  fi
done

if [ "$(real_state)" != "$state0" ]; then
  echo "FAIL  the tests changed a file in ~/.local/state/secret"; broken=$((broken + 1))
fi

# With the tools here, only these checks can be skipped: 015 needs the installed app, 033 needs macOS 26.
if [ $have_swift -eq 1 ] && [ $have_xcode -eq 1 ]; then
  skipped="$(cd "$OUT" && for p in "${parts[@]}"; do grep '^skip' "$p.log"; done | grep -vE '^skip  (015|033):')"
  if [ -n "$skipped" ]; then
    echo; echo "FAIL  skipped, but the tools are here:"; echo "$skipped"; broken=$((broken + 1))
  fi
fi

echo
grep -h '^FAIL' "$OUT"/*.log
echo "passed: $pass, failed: $((fail + broken))"
[ $((fail + broken)) -eq 0 ]
