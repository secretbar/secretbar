# Feature Specification: The command and SecretBar as one product

**Feature Branch**: `feat/045-one-product`

**Created**: 2026-11-29

**Status**: Implemented 2026-11-29, tests/run.sh 623 pass. T010 closed 2026-12-10, some windows not checked by hand (see `tasks.md`)

**Input**: The owner asked (2026-11-29) for a better link between the command and the app. The
owner sees "some sh script" and other technical names. All parts must feel like one product.

## Decisions

- If SecretBar is built next to the command, its windows replace the `osascript` windows. They
  have the icon and the language of SecretBar. Without the app, the command uses `osascript`.
- The command starts only the app in its own `build` folder. This folder already has the helpers
  that the command trusts. An app in another folder could be a replaced copy.
- An old SecretBar does not know these windows. It would start as an app, and the command would
  wait for it. Thus the command first reads the mark `SecretBarDialogs` in `Info.plist`.
- A shell gets the name "a shell command" in the Touch ID window and in SecretBar. The log keeps
  `sh` and adds the name of the current folder (`in=shop`).
- The log never has the text of a shell command, because the text can contain a value.
- The folder is only a hint. A process can select its folder, so it gives no more access.
- The name of the store helper does not change. A new name changes its signature, and the owner
  must then repair the store.

<!-- STE deviation: the heading below and the Given/When/Then lines come from the spec-kit template. -->

## User Scenarios & Testing *(mandatory)*

### User Story 1 - One look for all windows (Priority: P1)

1. **Given** the app is built, **When** the owner runs `secret ask`, **Then** the window of
   SecretBar takes the value, and the command stores it.
2. **Given** `secret gh`, **Then** the window shows the secret, the name in GitHub and the flags.
   The Return key does not send the value.
3. **Given** there is no app or an old app, **Then** the `osascript` window opens as before.
4. **Given** the owner selects Cancel, **Then** the command stops, and no second window opens.

### User Story 2 - Clear names (Priority: P1)

1. **Given** an agent runs `sh -c` in the folder `shop`, **Then** the Touch ID window and the
   activity show "a shell command in shop".
2. **Given** YOLO or a lease gave the value, **Then** the details of the event show it.

### User Story 3 - From the command to the app and back (Priority: P2)

1. **Given** SecretBar runs, **When** the command changes a secret, **Then** the app shows the
   change in about one second.
2. **Given** `secret open NAME`, **Then** SecretBar opens this secret. Without a name, it opens the
   main window.
3. **Given** a problem with the helper, **Then** the app shows the full path of the command that
   repairs it.

## Requirements *(mandatory)*

- **FR-001**: `SecretBar --dialog KIND` shows one window and exits. It makes no menu bar icon.
  The codes are 0 (OK), 1 (Cancel) and 64 (unknown kind).
- **FR-002**: Only code 64 opens the `osascript` window. A crash is a failure, not a confirmation.
- **FR-003**: The hook stops `SecretBar --dialog` from an agent. A false window could collect a value.
- **FR-004**: `SECRET_NO_DIALOG=1` opens no window, as before.
- **FR-005**: The log field stays compatible: the program is first, and `in=`, `yolo` and
  `lease=` can follow.
- **FR-006**: FSEvents starts an update of the app. Timers stay as a fallback.
- **FR-007**: A `secretbar:` link only moves to a known secret. It copies and changes nothing.
- **FR-008**: Help, completion, README and the agent rules have `secret open`.
- **FR-009**: All new interface strings have the seven translations.

## Success Criteria *(mandatory)*

- **SC-001**: With the app, no window of the product has the look of a script.
