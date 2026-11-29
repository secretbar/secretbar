# Implementation Plan: Native interface

**Branch**: `feat/044-native-ui` | **Spec**: `specs/044-native-ui/spec.md`

## Change

- `Model.swift`: `Store` uses `@Observable`. A loop in a task replaces the timer. `Feedback`
  replaces the toast. An error in a window uses `NSAlert.beginSheetModal`. Without a window, the
  result is a notification that goes away after 30 seconds.
- `Views.swift`: `SearchField` (the AppKit control `NSSearchField`), `SecretPicker` (the search
  and a system `List`) and `SecretRow`. The menu and the quick search use the same picker.
- `QuickPanel.swift`: a panel that does not activate the app. On macOS 26 it uses
  `NSGlassEffectView`. On macOS 15 it is a standard panel. `HUD` goes away.
- `MainWindow.swift`: `NavigationSplitView` with three columns, `searchable` and grouped forms.
- `Settings.swift` (new): the `Settings` scene with five tabs.
- `SecretBarApp.swift`: the menu commands and the Dock icon while a window is open.
- `Intents.swift`: three actions that read no values.

## Native parts that stay in AppKit

- `NSSearchField`: in a panel without a toolbar, `searchable` shows no field.
- `NSPanel`: SwiftUI has no panel that gets the keys without an activation of the app.
- `RegisterEventHotKey`: the only public API for a global key without the Accessibility permission.

## Complexity Tracking

There are no deviations from the constitution.
