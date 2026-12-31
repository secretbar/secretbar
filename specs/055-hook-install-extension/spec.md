# Feature Specification: the hook, the installer, the extension and the bridge fail safely

**Feature Branch**: `fix/055-hook-install-extension`
**Created**: 2026-12-31
**Status**: Implemented 2026-12-31, the manual checks (T006) are open

## Problem

- The hook stopped `secret get`, but not the same command with a path, in `if`, or in `bash -c`.
- A hook path with a space never started. Claude Code then ran each command without the guard.
- `install.sh` deleted the installed app before the copy. It moved the link before the builds.
- The Safari extension did not get the cookies of the parent domain, often the login.
- A late answer of the Passwords helper could go to the next item: the password of another site.
- `cookie bridge stop` could end a foreign process. A refused large jar ended the daemon.

## Requirements

- **FR-001**: The hook finds a command after a path, a word of the shell, `env`, `timeout`, `eval` and
  `sh -c`. It also covers `.env.local` and similar files, and `env` in `sh -c` of `secret run`.
- **FR-002**: `install-claude.sh` quotes the path, keeps links and writes the settings in one step.
- **FR-003**: `install.sh` replaces an app only with a complete copy. The link moves after the builds. It
  stays when the Secure Enclave store is on and its helper is missing.
- **FR-004**: The extension joins the cookies of the page address and of the domain.
- **FR-005**: After a timeout, the Passwords session ends. An error status is not "missing".
- **FR-006**: The daemon has a time limit for a whole request and a thread for each client. A failed
  import does not end it. `start` and `stop` check that the process is the daemon.

- **FR-007**: `tests/run.sh` ends a test file that hangs, and shows its processes and last checks. One CI
  job hung on macOS 26 with an empty log. The cause is not known.

## Out of scope

The hook also stops some harmless commands, for example `grep` for the name of the store helper. A
weaker rule is a decision of the owner. The formula in the tap does not build the daemon yet.
