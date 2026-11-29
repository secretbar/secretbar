# Tasks: Native notifications

**Input**: `specs/043-native-notifications/` (spec.md, plan.md)

<!-- STE deviation: spec-kit task lines keep the file, the action and the conditions in one item. -->

- [x] T001 `app/SecretBar/Notifications.swift` and the project file: types, categories, the delegate, the permission before the first notification (FR-001, FR-002)
- [x] T002 `AccessEvent.changes` with checks in `--selftest` (FR-003, FR-004)
- [x] T003 `Model.swift`: events from the status, the daily mark only after success (FR-005)
- [x] T004 `MainWindow.swift`: the section "Notifications" in the settings
- [x] T005 `Localizable.xcstrings`: seven translations (FR-006)
- [x] T006 `tests/run.sh` passes
- [ ] T007 Manual check with the installed app: the permission, the banner, each action, the click
