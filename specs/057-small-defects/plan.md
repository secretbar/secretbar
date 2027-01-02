# Plan

- All changes are in `bin/secret`. The constitution stays as it is.
- **FR-003:** bash 3.2 runs a trap only after the command in the foreground ends. So CMD and the two
  masks run in the background and the script waits for them. bash starts a background process with
  SIGINT ignored and stdin from `/dev/null`: `<&0` keeps stdin, and the small perl start that
  `run_child` has already puts SIGINT and SIGQUIT back. `run` without a mask and a jar still
  replaces itself with CMD.
- **FR-004:** three jars (before, after, stored now), key `domain|path|name`.
- **FR-007:** both dates count in UTC.
- Tests: `tests/parts/command.sh`, `cookies.sh`, `terminal.sh`, `store.sh`. Each new check must fail on
  the old code, except the ones that guard what worked before (stdin, Ctrl-C, exit codes).
