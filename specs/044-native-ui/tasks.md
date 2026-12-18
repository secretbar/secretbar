# Tasks: Native interface

**Input**: `specs/044-native-ui/` (spec.md, plan.md)

<!-- STE deviation: spec-kit task lines keep the file, the action and the conditions in one item. -->

- [x] T001 `Model.swift`: Observation, system feedback (FR-004)
- [x] T002 `Views.swift`: the search field, the picker, the row and the menu window (FR-001, FR-002)
- [x] T003 `QuickPanel.swift`: the panel with Liquid Glass and the fallback, no HUD (FR-001)
- [x] T004 `MainWindow.swift`: three columns, the system search and forms (FR-001, FR-002)
- [x] T005 `Settings.swift` and the project file: the settings scene (FR-003)
- [x] T006 `SecretBarApp.swift`: the menu commands, the Dock icon while a window is open
- [x] T007 `Intents.swift`: copy a reference, find expiring secrets, lock
- [x] T008 `Localizable.xcstrings`: new strings with seven translations, no strings without a use (FR-006)
- [x] T009 `tests/run.sh`: the checks of the sources (FR-005). All tests pass
- [x] T010 CI on macOS 15 and macOS 26 (FR-007)
- [x] T011 Manual check: the menu, the quick search, the settings, the menu commands, the keyboard, VoiceOver
  - 2026-12-18, `SecretBar --demo`, English and German: the menu bar window opens from the status item, the quick search opens from the menu Secret and finds `SHOP_JWT_SECRET` by `jwt`, the settings open with ⌘, (five tabs), the menu Secret has all commands, ↓ moves the selection in the list. VoiceOver: the accessibility tree of the main window, the settings, the quick search (window "Quick Search", focus in the field) and the menu bar window labels each button and row. VoiceOver speech itself was not run. The menu bar window has no accessibility title.
  - 2026-12-02: the main window (sidebar, list, detail), the settings window (⌘, and the five tabs) checked.
  - Open: the menu, the quick search, the menu commands, VoiceOver
