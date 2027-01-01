"""Line coverage of the scripts and the Swift code (056). tests/coverage.sh calls it.

  report.py instrument TREE COV BASH5   change the scripts in TREE so that they write a trace
  report.py bash FILE TRACE SHFMT      the lines without tests (self-check)
  report.py report TREE COV SHFMT MIN  the table, compared with the limits in MIN
"""
import json, pathlib, platform, re, subprocess, sys

SCRIPTS = ["bin/secret", "install.sh", "hooks/install-claude.sh"]
HOOK = "hooks/claude-pretooluse.sh"
MARK = re.compile(rb"^(@+)cov:(\d+): ", re.M)


def instrument(tree, cov, bash5):
    for name in SCRIPTS:
        path = tree / name
        trace = cov / (name.replace("/", "_") + ".trace")
        first, rest = path.read_text().split("\n", 1)
        assert first == "#!/bin/bash", name
        # On an existing line, so that the line numbers stay. bash 3.2 has no BASH_XTRACEFD.
        add = ("set -euo pipefail; if [ \"${BASH_VERSINFO[0]}\" -ge 5 ]; then PS4='@cov:${LINENO}: '; "
               f"exec 19>>'{trace}'; BASH_XTRACEFD=19; set -x; fi\n")
        assert rest.count("\nset -euo pipefail\n") + rest.startswith("set -euo pipefail\n") == 1, name
        path.write_text(f"#!{bash5}\n" + rest.replace("set -euo pipefail\n", add, 1))
    path = tree / HOOK
    text = path.read_text()
    assert text.startswith("#!/usr/bin/perl\n")
    path.write_text(text.replace("#!/usr/bin/perl\n", f"#!/usr/bin/perl -I{tree}/tests/coverage -d:CovLines\n", 1))


def commands(path, shfmt):
    """The simple commands as (line, first, last): a trace of a line from first to last means that
    the command ran. Also the ranges where bash gives wrong lines."""
    tree = json.loads(subprocess.run([shfmt, "--to-json", "-ln", "bash"], input=path.read_bytes(),
                                     check=True, capture_output=True).stdout)
    found, wrong = [], []

    def walk(node, stmt, subst):
        if isinstance(node, list):
            for n in node:
                walk(n, stmt, subst)
        elif isinstance(node, dict):
            kind = node.get("Type")
            if kind in ("CallExpr", "DeclClause", "TestClause", "ArithmCmd", "LetClause"):
                line = node["Pos"]["Line"]
                found.append((line, subst or line, node["End"]["Line"]))
            if kind in ("CmdSubst", "ProcSubst"):
                first, last = node["Pos"]["Line"], node["End"]["Line"]
                if first != last:
                    # bash 5.3 counts the lines in its own print of the text: such commands are
                    # not in the result, and near them only the trace of the top level counts.
                    wrong.append((first, 2 * last - first))
                    return
                # The commands get the line on which the command around the substitution starts.
                subst = subst or stmt
            if kind is None and "Cmd" in node:
                stmt = node["Pos"]["Line"]
            for n in node.values():
                walk(n, stmt, subst)
    walk(tree, 1, None)
    return found, wrong


def bash_lines(path, trace, shfmt):
    found, wrong = commands(path, shfmt)
    hit = set()
    for depth, n in set(MARK.findall(trace.read_bytes()) if trace.exists() else []):
        if len(depth) == 1 or not any(a <= int(n) <= b for a, b in wrong):
            hit.add(int(n))
    lines = {}
    # bash can give a line inside a command of several lines, so the whole range counts. A line with
    # several commands is covered when one of them ran: this is line coverage, not branch coverage.
    for line, first, last in found:
        lines[line] = lines.get(line, False) or any(n in hit for n in range(first, last + 1))
    # the line that starts the trace (instrument) is not in the trace
    source = [""] + path.read_text().splitlines()
    return {n: ran or (bool(hit) and "BASH_XTRACEFD=19" in source[n]) for n, ran in lines.items()}


def perl_lines(path, out):
    lines = {}
    for row in (out.read_text().splitlines() if out.exists() else []):
        kind, *nums = row.split()
        for n in map(int, nums):
            lines[n] = lines.get(n, False) or kind == "hit"
    # perl runs these before the debugger starts
    source = [""] + path.read_text().splitlines()
    return {n: ran for n, ran in lines.items() if not source[n].startswith("use ")}


def swift_lines(tree, cov):
    """file → {line: ran}, from the segments of llvm-cov."""
    bins = sorted(str(p) for p in (cov / "bin").iterdir())
    raws = sorted(str(p) for p in (cov / "raw").glob("*.profraw"))
    subprocess.run(["xcrun", "llvm-profdata", "merge", "-sparse", *raws, "-o", str(cov / "all.profdata")], check=True)
    files = {}
    # one call for each binary: a class or a main of the same name in two binaries must not mix
    for b in bins:
        text = subprocess.run(["xcrun", "llvm-cov", "export", "-format=lcov", "-arch", platform.machine(), b,
                               "-instr-profile", str(cov / "all.profdata")],
                              check=True, stdout=subprocess.PIPE, text=True).stdout
        lines = None
        for row in text.splitlines():
            if row.startswith("SF:"):
                path = pathlib.Path(row[3:])
                lines = files.setdefault(str(path.relative_to(tree)), {}) if path.is_relative_to(tree) else None
            elif row.startswith("DA:") and lines is not None:
                n, count = row[3:].split(",")[:2]
                lines[int(n)] = lines.get(int(n), False) or int(count) > 0
    return files


def ranges(nums):
    out = []
    for n in sorted(nums):
        if out and n == out[-1][1] + 1:
            out[-1][1] = n
        else:
            out.append([n, n])
    return " ".join(f"{a}" if a == b else f"{a}-{b}" for a, b in out)


def report(tree, cov, shfmt, minimum):
    files = {n: bash_lines(tree / n, cov / (n.replace("/", "_") + ".trace"), shfmt) for n in SCRIPTS}
    files[HOOK] = perl_lines(tree / HOOK, cov / "hook")
    files.update(sorted(swift_lines(tree, cov).items()))
    limits = {}
    for row in minimum.read_text().splitlines():
        if row and not row.startswith("#"):
            limit, name = row.split()
            limits[name] = float(limit)
    bad, table, missing = [], [], []
    rows = [(n, sum(v.values()), len(v)) for n, v in files.items()]
    rows.append(("total", sum(r[1] for r in rows), sum(r[2] for r in rows)))
    for name, ran, total in rows:
        value = 100 * ran / total if total else 0.0
        limit = limits.pop(name, None)
        if limit is None:
            bad.append(f"{name}: no limit in tests/coverage.min")
        elif value < limit:
            bad.append(f"{name}: {value:.1f} % is below the limit {limit:g} %")
        table.append(f"| `{name}` | {value:.1f} % | {ran} / {total} | {'-' if limit is None else f'{limit:g} %'} |")
        if name in files:
            missing.append(f"{name}: {ranges(n for n, ok in files[name].items() if not ok)}")
    bad += [f"{name}: a limit, but no such file" for name in limits]
    text = "| File | Lines | Ran / all | Limit |\n|---|---:|---:|---:|\n" + "\n".join(table) + "\n"
    (cov / "report.md").write_text(text)
    (cov / "missing.txt").write_text("\n".join(missing) + "\n")
    print(text)
    for b in bad:
        print("FAIL ", b)
    return 1 if bad else 0


if __name__ == "__main__":
    mode, *args = sys.argv[1:]
    if mode == "instrument":
        instrument(pathlib.Path(args[0]), pathlib.Path(args[1]), args[2])
    elif mode == "bash":
        got = bash_lines(pathlib.Path(args[0]), pathlib.Path(args[1]), args[2])
        print(ranges(n for n, ok in got.items() if not ok))
    else:
        sys.exit(report(*map(pathlib.Path, args[:2]), args[2], pathlib.Path(args[3])))
