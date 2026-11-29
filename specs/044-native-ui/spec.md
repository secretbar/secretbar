# Feature Specification: Native interface

**Feature Branch**: `feat/044-native-ui`

**Created**: 2026-11-29

**Status**: Implemented 2026-11-29, tests/run.sh 604 pass, the manual check T011 is open

**Input**: The owner asked (2026-11-29) to replace each part that is not native with a native one,
as the Apple guidelines tell, and to integrate SecretBar more closely with macOS 27.

## Decisions

- System controls replace the custom ones. The custom HUD, toasts, cards, capsules, gradients,
  search fields and key hints go away. Text uses the system text styles.
- macOS 15 stays the oldest version. Liquid Glass of macOS 26 has a check for the compiler and
  for the system. macOS 15 gets the system material.
- After a copy, the menu bar icon shows a check mark for a short time. If SecretBar is not the
  active app, a quiet notification shows the result. It goes away after 30 seconds.
- An open window shows a success in its subtitle and an error in a system alert.
- While a window is open, SecretBar has a Dock icon and a menu bar with its commands. Without
  windows, it is only in the menu bar.
- The global key stays on `RegisterEventHotKey`. macOS 27 has no other public API for a global
  key that works without the Accessibility permission.
- Control Center controls and widgets need an extension with the sandbox entitlement. Principle
  III permits no entitlements, so they are out of scope.

<!-- STE deviation: the heading below and the Given/When/Then lines come from the spec-kit template. -->

## User Scenarios & Testing *(mandatory)*

### User Story 1 - SecretBar looks and works as a system app (Priority: P1)

1. **Given** the main window, **Then** it has three system columns: the sidebar, the list and the
   details. The search is the system search field, and ⌘F opens it.
2. **Given** an open window, **When** the owner presses Command-comma, **Then** the system
   settings window of SecretBar opens.
3. **Given** a selected secret, **Then** the menu "Secret" has its actions with their keys, and ⌘C
   copies the reference.
4. **Given** the quick search on macOS 26 or later, **Then** its window has the Liquid Glass
   material.
5. **Given** the menu or the quick search, **When** the owner uses the arrow keys and Return,
   **Then** the selection of the system list moves, and Return copies the reference.

### User Story 2 - Siri, Spotlight and Shortcuts (Priority: P2)

1. **Given** Shortcuts, **Then** it has the actions "Copy Secret Reference", "Find Expiring
   Secrets" and "Lock SecretBar". These actions read no values.

## Requirements *(mandatory)*

- **FR-001**: The interface has no custom HUD, toast, card, capsule, gradient or search field.
- **FR-002**: Text has system text styles and no fixed size.
- **FR-003**: The settings are a `Settings` scene with system tabs.
- **FR-004**: The state uses Observation in place of `ObservableObject`.
- **FR-005**: `tests/run.sh` checks FR-001, FR-002 and FR-004 in the sources.
- **FR-006**: All new strings have the seven translations. Strings that have no use go away.
- **FR-007**: The app builds on the macOS 15 and macOS 26 CI images.

## Success Criteria *(mandatory)*

- **SC-001**: All the present functions work, also with the keyboard only and with VoiceOver.
