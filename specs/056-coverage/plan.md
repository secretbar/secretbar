# Plan

- **Swift:** `-profile-generate -profile-coverage-mapping`, `LLVM_PROFILE_FILE` with `%c`, so that a
  process that gets a signal still leaves its counts. `llvm-cov export` gives the lines.
- **bash:** a copy of the repository on which the scripts start with bash 5 and write `set -x` to a
  separate descriptor (`BASH_XTRACEFD`, absent in bash 3.2). The added code stays on an existing
  line, so the line numbers do not move. `shfmt --to-json` gives the lines of the commands. The
  normal run stays on bash 3.2 and decides if the tests pass.
- **perl:** a small debugger module: perl itself knows the lines that can run.
- The trace holds only the line number and the command of fictional test data. It is deleted at the end.
- A substitution on several lines gets wrong line numbers from bash 5.3, so its commands are not
  counted (5 places in `bin/secret`).
- CI: the job `coverage` on macos-26, for pull requests and manual runs. It is not a required check
  until the owner adds it. A push to `main` does not run it: a release would wait for it too.
