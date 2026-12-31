# Implementation Plan: values are not lost, changed or shown by mistake

**Spec**: `specs/051-values-not-lost/spec.md`

## Changes in `bin/secret`

- `run_child`: sets the variables in a subshell and calls `exec`. The environment of the caller is
  saved at the start of `run`, before the script sets its own variables. Names that bash does not let
  a script set go through `perl`, in the environment, not in argv.
- `sec_read`: reads with `security -g` and decodes the hex form. The form of `-w` does not tell a hex
  value from a value that was stored as hex.
- `sec_line`: one place for the `add-generic-password` line. `security -i` cuts a line at 4096
  bytes, so a longer line is refused.
- `list_load`: one listing in three arrays, with an error when the listing fails. It replaces six
  copies of the same loop.
- `check_name` refuses the internal names.

## Behavior changes (constitution V)

- `set NAME VALUE extra` and `note NAME a b` were accepted and lost the extra words. Now they fail.
- `cookie import` over a secret that is not a jar fails without `--replace`.
- `import` makes one `security` call per value, not one session for all. It is slower, and each
  write has its own result.

## Constitution check

No value in argv, no new dependency, no new window. No other deviation.
