# Feature Specification: a secret in the Passwords app

**Feature Branch**: `046-passwords-sync`. The work goes on in the branch `andrewkomkov/passwords-sync`.

**Created**: 2026-12-10

**Status**: Released in 1.12.0 (2026-12-10), all tasks done

**Input**: The owner asked for a sync with the native Passwords app (iCloud Keychain). One command
writes a password from the store to Passwords. The two copies stay the same. A check of the
differences or the opposite direction is also welcome. Example from the owner, with fictional data:
`secret passwords push SHOP_ADMIN_PASSWORD --user admin@shop.test --site shop.example.com`.

For an app without Apple entitlements, macOS has no API for this (`research.md`). The command uses
the native messaging helper of macOS for the iCloud Passwords browser extension, through an
installed browser that the helper accepts.

## User Scenarios and Testing *(mandatory)*

### User Story 1 - Put a secret into Passwords (Priority: P1)

1. **When** a human or an agent runs `secret passwords push NAME --site SITE --user USER`, **Then**
   the command reads NAME. The protected stores ask for Touch ID. The command starts the browser
   headless, and macOS shows a pairing code. A window of the command asks for the code and shows
   the names. After the code, Passwords has an item for SITE and USER with the value of NAME.
   iCloud syncs it.
2. If Passwords already has an item for SITE and USER, the command changes its password.
3. The command remembers the link NAME → SITE, USER. `secret passwords push NAME` uses the link.
   `secret passwords push --all` sends all linked secrets with one code.
4. The output and the log contain names, sites and users. They contain no values.
5. The result for each name is `created`, `updated` or `unchanged` (the value was the same).

### User Story 2 - Check that the two are the same (Priority: P1)

1. **When** the human or the agent runs `secret passwords status [NAME...]`, **Then** the command
   compares the value of each linked secret with the password in Passwords. It prints
   `in sync`, `differs` or `missing` for each name. The output has no values.
2. The exit code is 0 when all names are `in sync`, 1 otherwise.

### User Story 3 - See and remove links (Priority: P2)

1. `secret passwords ls` prints NAME, SITE and USER of each link. It reads no value. It asks for
   no code.
2. `secret passwords forget NAME` removes the link. The item in Passwords stays.
3. `secret mv` moves the link to the new name. `secret rm` removes the link.

### User Story 4 - Take a password from Passwords (Priority: P3)

1. `secret passwords pull NAME [--site SITE --user USER]` stores the password of the Passwords item
   as NAME (new or changed value, the comment stays). The value goes from the helper to the store
   through a pipe. It is not printed.

### Edge Cases

- No accepted browser is installed: error with the list of the browsers.
- The human cancels the code window, or `SECRET_NO_DIALOG=1`: error, no value goes out.
- A wrong code: error "pairing failed", no value goes out.
- `--site` with a URL (`https://shop.example.com/login`): the command keeps the host.
- `--site` or `--user` with a space, a tab or a line break, or an empty `--user`: error.
- `--title`: error. The protocol has no title. Passwords names the item after the site.
- A site in a reserved top-level domain (`.invalid`, `.test`): the helper of macOS answers
  "success" and stores nothing. The command checks the item after the write and reports it.
- `push` of NAME that has no link and no `--site`/`--user`: error.
- The protocol has no delete. The command does not remove items from Passwords.
- One-time codes (TOTP) are out of scope.

## Requirements *(mandatory)*

- **FR-001**: `secret passwords push|status|pull|ls|forget` as in the stories.
- **FR-002**: a value goes from `bin/secret` to the helper `secret-passwords` only on stdin, then
  over the pipe of the browser (`--remote-debugging-pipe`) to the extension. It is not in an
  `argv`, a file or the browser storage.
- **FR-003**: each run needs the pairing code that macOS shows. The command asks for it in a
  window (SecretBar, else `osascript`) or in the terminal. The window shows the action and the
  names. YOLO does not remove it.
- **FR-004**: the helper starts only a browser from the list of the Passwords helper of macOS
  (bundle ID and team ID). It checks the code signature of the browser first.
- **FR-005**: the browser runs with a new temporary profile (mode 700). The helper removes it
  after the run, also after an error or a signal.
- **FR-006**: the access log writes `passwords-push`, `passwords-status`, `passwords-pull` with the
  names and `USER@SITE`, no values.
- **FR-007**: the Claude Code hook blocks direct calls of `secret-passwords` and the test variables
  `SECRET_PASSWORDS_HELPER` and `SECRET_PASSWORDS_PIN`.
- **FR-008**: the links are in `~/.local/state/secret/passwords` (mode 600): NAME, SITE, USER.

## Success Criteria *(mandatory)*

- **SC-001**: a secret gets into Passwords with one command, one Touch ID and one code.
- **SC-002**: `status` shows a changed value as `differs`, with no value in the output.
- **SC-003**: no value appears in the output, the log, an `argv` or a file.

## Assumptions

- The human is at the Mac: macOS shows the code for each run.
- iCloud Keychain is on. The helper of macOS writes to the default Passwords group.
