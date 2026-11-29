# Implementation Plan: The command and SecretBar as one product

**Branch**: `feat/045-one-product` | **Spec**: `specs/045-one-product/spec.md`

## Change

- `bin/secret`:
  - `app_dialog` starts the app from `build` if the mark is in `Info.plist`.
  - `dialog`, `ask_password` and `confirm` use it first.
  - `program_label` and `work_folder` make the text for Touch ID and the log.
  - `cmd_open` opens a `secretbar:` link in the installed app.
- `app/SecretBar/Dialog.swift` (new): the windows for `ask`, `password` and `github`. `NSAlert`
  with `NSSecureTextField` shows them. The panel gets the keys without an activation of the app.
- `app/SecretBar/SecretBarApp.swift`: the new start point `Launch` handles `--dialog` and
  `--selftest` before SwiftUI starts and before `Store` starts its tasks.
- `app/SecretBar/Info.plist` (new): the mark and the `secretbar` link type. Xcode adds the
  generated keys. The checksums in `install.sh`, `app/build.sh` and `tests/run.sh` include it.
- `app/SecretBar/Watcher.swift` (new): FSEvents for the store and the logs, with a delay of
  0.3 seconds.
- `Model.swift`: `RunDetail` reads the detail field of the log.

## Complexity Tracking

| Deviation | Reason |
|---|---|
| Principle III: the window process of SecretBar holds a value that the person types | The process replaces `osascript`, which held the same value. It sends the value only to the pipe of the command and then exits. It cannot read the store. The menu bar app does not get the value. |
| Principle V: the Touch ID text of a shell changes from `sh` to "a shell command in FOLDER" | The owner asked for clear names. The log field keeps `sh` first. |
