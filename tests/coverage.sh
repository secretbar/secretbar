#!/bin/bash
# The coverage of the tests in lines (056), measured on a copy of the repository.
#   tests/coverage.sh [OUTDIR]    OUTDIR gets report.md and missing.txt (default: build/coverage)
# Needs Xcode, bash 5 (COV_BASH or PATH) and shfmt (COV_SHFMT or PATH). The normal tests/run.sh
# decides if the tests pass: it uses bash 3.2 and the helpers without the counters.
# Exit 1: a check failed or a file is below its limit in tests/coverage.min.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
out="${1:-$root/build/coverage}"
bash5="${COV_BASH:-$(command -v bash)}"
shfmt="${COV_SHFMT:-$(command -v shfmt || true)}"
# shellcheck disable=SC2016
[ "$("$bash5" -c 'echo "${BASH_VERSINFO[0]}"')" -ge 5 ] || { echo "coverage: bash 5 not found (COV_BASH)" >&2; exit 2; }
[ -x "$shfmt" ] || { echo "coverage: shfmt not found (COV_SHFMT)" >&2; exit 2; }
report() { /usr/bin/python3 "$root/tests/coverage/report.py" "$@"; }

mkdir -p "$out"; out="$(cd "$out" && pwd -P)"
work="$(mktemp -d "$out/work.XXXXXX")"
# COV_KEEP=1 keeps the raw data, to run the report again
[ -n "${COV_KEEP:-}" ] || trap 'rm -rf "$work"' EXIT
tree="$work/tree"
mkdir -p "$tree" "$work/raw" "$work/bin" "$work/tools"

# The numbers are worth nothing when the method is wrong: first a script with a known answer.
cp "$root/tests/coverage/known.sh" "$work/known.sh"
( cd "$work" && PS4='@cov:${LINENO}: ' BASH_XTRACEFD=19 "$bash5" -x known.sh 19> known.trace > /dev/null )
known="$(report bash "$work/known.sh" "$work/known.trace" "$shfmt")"
want="$(grep -nE 'echo never( ;;)?$' "$work/known.sh" | cut -d: -f1 | paste -sd' ' -)"
[ "$known" = "$want" ] || { echo "coverage: the self-check gave '$known', not '$want'" >&2; exit 1; }

( cd "$root" && git ls-files -co --exclude-standard -z | while IFS= read -r -d '' f; do [ ! -e "$f" ] || printf '%s\0' "$f"; done \
  | rsync -a --from0 --files-from=- ./ "$tree/" )
report instrument "$tree" "$work" "$bash5"

# The build scripts stay as they are: these two tools in PATH add the counters.
swiftc="$(command -v swiftc)"; xcodebuild="$(command -v xcodebuild)"
cat > "$work/tools/swiftc" <<EOF
#!/bin/bash
src=""; bin=""; prev=""
for a in "\$@"; do
  case "\$a" in "$tree"/*.swift) src="\$a" ;; -typecheck|--version) exec "$swiftc" "\$@" ;; esac
  [ "\$prev" != -o ] || bin="\$a"
  prev="\$a"
done
[ -n "\$src" ] && [ -n "\$bin" ] || exec "$swiftc" "\$@"
"$swiftc" "\$@" -profile-generate -profile-coverage-mapping || exit
cp "\$bin" "\$(mktemp "$work/bin/helper.XXXXXX")"
EOF
cat > "$work/tools/xcodebuild" <<EOF
#!/bin/bash
[ "\${1:-}" = -project ] || exec "$xcodebuild" "\$@"
exec "$xcodebuild" "\$@" OTHER_SWIFT_FLAGS='\$(inherited) -profile-generate -profile-coverage-mapping' \\
  OTHER_LDFLAGS='\$(inherited) -fprofile-instr-generate'
EOF
chmod +x "$work/tools/swiftc" "$work/tools/xcodebuild"

rc=0
# %c: a process that a signal ends still leaves its counts. %4m: a few files for each binary.
PATH="$work/tools:$PATH" LLVM_PROFILE_FILE="$work/raw/%4m%c.profraw" COV_PERL_OUT="$work/hook" \
  "$tree/tests/run.sh" > "$out/tests.log" 2>&1 || rc=1
grep '^FAIL' "$out/tests.log" | sort -u || true
tail -1 "$out/tests.log"
cp "$tree/build/SecretBar.app/Contents/MacOS/SecretBar" "$work/bin/app"
report report "$tree" "$work" "$shfmt" "$root/tests/coverage.min" || rc=1
cp "$work/report.md" "$work/missing.txt" "$out/"
echo "lines without tests: $out/missing.txt"
exit "$rc"
