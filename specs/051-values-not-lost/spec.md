# Feature Specification: values are not lost, changed or shown by mistake

**Feature Branch**: `fix/051-values-not-lost`
**Created**: 2026-12-31
**Status**: Implemented 2026-12-31

## Problem

A full read of `bin/secret` found defects that lose a value, change it or show it. Each one was
reproduced on a temporary keychain or follows from the code.

## Requirements

- **FR-001**: `secret run` starts CMD as a program. A name of a shell function or of a shell builtin
  does not run code of the script. The mask also covers the text of a cookie jar.
- **FR-002**: The variables of a `.env` file and the variables of the caller reach CMD without a
  change, and they do not change the work of the script. This includes names that the script or
  bash uses (`VERSION`, `LOG`, `mask`, `UID`).
- **FR-003**: `import` stores each value with its own check. When one write fails, the file does not
  change. A value that is too long for the file keychain stops with the reason.
- **FR-004**: `import` of a symlink changes the file that the link points to.
- **FR-005**: A refused or failed read is an error and never an empty value. `mv`, `gh`, `copy`,
  `safari fill` and the merge of a jar stop.
- **FR-006**: `export` takes the names, comments, dates and values from one listing.
- **FR-007**: A failed listing is an error, not an empty store.
- **FR-008**: The commands refuse the internal names `__secret-cli.*`.
- **FR-009**: The file keychain without Touch ID gives a non-ASCII value back as it was stored.
- **FR-010**: `cookie import` does not replace a secret that is not a cookie jar, unless
  `--replace` is given.
- **FR-011**: `set` and `note` refuse extra arguments.
- **FR-012**: In a `.env` line, `KEY= # text` is an empty value, `\\n` in double quotes is a
  backslash and `n`, and a single `"` is an unclosed quote.
- **FR-013**: `touchid off` checks that each value fits the file keychain before it changes anything.

## Success criteria

- **SC-001**: `tests/run.sh` has a check for each requirement. The checks fail on the old code.
