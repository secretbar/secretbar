# Tasks: The command and SecretBar as one product

**Input**: `specs/045-one-product/` (spec.md, plan.md)

<!-- STE deviation: spec-kit task lines keep the file, the action and the conditions in one item. -->

- [x] T001 `Dialog.swift`, `Info.plist`, `Launch`: the windows and the exit codes (FR-001)
- [x] T002 `bin/secret`: the windows of the app, then `osascript` (FR-002, FR-004)
- [x] T003 `hooks/claude-pretooluse.sh`: the rule for `--dialog` (FR-003)
- [x] T004 `bin/secret` and `Model.swift`: program and folder names, the detail field (FR-005)
- [x] T005 `Watcher.swift`: live updates (FR-006)
- [x] T006 `secret open`, the `secretbar:` link, help, completion, README, rules (FR-007, FR-008)
- [x] T007 `Localizable.xcstrings`: seven translations (FR-009)
- [x] T008 `install.sh`, `app/build.sh`, `tests/run.sh`: checksums with `Info.plist`
- [x] T009 `tests/run.sh`: checks for T001 to T006. All tests pass
- [x] T010 Manual check with an unlocked screen: each window, the focus in the field, Cancel, `secret open`, live updates
  - 2026-12-02, macOS 27.2, installed app: the `unlock` window (install.sh), the `ask` window, Cancel and OK, `secret open`,
    live updates after `gen` and `rm` (less than 1.5 s) checked. The field takes the keys when the terminal is the
    active app. When another app is active, the window is on top, but the keys stay in that app until a click.
  - Not checked by hand: the `github` window (YOLO is on, then `secret gh` shows no window), the backup windows,
    VoiceOver. The owner closed the task on 2026-12-10 without these checks. `--selftest` covers the parse of these windows
