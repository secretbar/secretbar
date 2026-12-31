# Feature Specification: SecretBar does not overwrite a secret and tells the truth about access

**Feature Branch**: `fix/054-app-truth`
**Created**: 2026-12-31
**Status**: Implemented 2026-12-31, the manual checks (T006) are open

## Problem

The audit of the app found one way to lose a value and several false statements to the owner.

- With the Secure Enclave store off, New Secret replaced an existing secret without a question.
- With YOLO or a lease on, the window said "Closed" and Lock Now was off.
- After an error of the helper, the old YOLO and lease state stayed on the screen.
- Opening the Touch ID settings could start a change of the policy.
- The confirmation windows showed text of an agent as text of the app.
- The rename sheet said that no `.env` file has a reference, although a file had one.

## Requirements

- **FR-001**: `secret set --new` refuses an existing name. SecretBar uses it for a new secret, and does
  not save when the store is off.
- **FR-002**: The status line, the icon and Lock Now follow the grace time, YOLO and the leases. An
  unknown state is not shown as "off".
- **FR-003**: The Touch ID picker changes the policy only on a choice of the owner.
- **FR-004**: The windows label the text of the caller, and show no control or bidi characters. Cancel
  has the focus. `secret gh` refuses control characters in its flags.
- **FR-005**: A refused Touch ID has its own message for each action.
- **FR-006**: References with quotes, spaces and CRLF are found. Comments are not references.
- **FR-007**: `secret gen -x DATE` stores the expiry date in one step.
- **FR-008**: A command that waits for a Touch ID window does not stop the polling. Logs are read off
  the main thread, and only their end.

## Out of scope

An open window after the death of its caller, the approval of the login item, and the count of open
windows. The split of `Model.swift` and unit tests come in a later feature.
