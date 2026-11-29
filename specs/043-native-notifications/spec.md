# Feature Specification: Native notifications

**Feature Branch**: `feat/043-native-notifications`

**Created**: 2026-11-29

**Status**: Implemented 2026-11-29, tests/run.sh 598 pass, the manual check T007 is open

**Input**: The owner asked (2026-11-29) for closer integration with macOS 27 and for better
notifications. All code that is not native must follow the Apple guidelines.

## Decisions

- The SDK of macOS 27.2 has no new API in UserNotifications. The feature uses the full set of the
  present API: categories, actions, threads, interruption levels and hidden previews.
- SecretBar asks for the permission before the first notification, not at launch. It does not ask
  for badges, because a menu bar app has no Dock badge.
- Time Sensitive notifications need an entitlement. Principle III permits no entitlements, so the
  levels are only `active` and `passive`.
- A notification has names only. With hidden previews, the system shows a general text.
- An action can only reduce access: turn YOLO off or revoke the lease. No action copies a value
  or turns YOLO on.

## User Scenarios & Testing *(mandatory)*

<!-- STE deviation: the heading above and the Given/When/Then lines come from the spec-kit template. -->

### User Story 1 - See and end the access of agents (Priority: P1)

The owner sees when YOLO or a lease starts, also when it starts in a terminal.

1. **Given** YOLO is off, **When** it goes on and SecretBar is not the active app, **Then** a
   notification with the action "Turn Off YOLO" comes.
2. **Given** that notification, **When** the owner selects the action, **Then** YOLO goes off.
3. **Given** a lease starts, **When** SecretBar is not active, **Then** a notification shows the
   count and the end time, with the action "Revoke Lease".
4. **Given** YOLO or the lease ends, **Then** its notification goes away.

### User Story 2 - Act on secrets that expire (Priority: P2)

1. **Given** a secret expired, **When** the owner clicks the notification, **Then** SecretBar
   opens the list "Expiring".
2. **Given** the system did not accept a notification, **Then** SecretBar tries again later.

### User Story 3 - Control the notifications (Priority: P2)

1. **Given** the settings, **Then** there is one switch for expiry and one for agent access, and a
   button that opens the system settings.
2. **Given** the permission is denied, **Then** the settings show it.

## Requirements *(mandatory)*

- **FR-001**: A delegate handles the click and the actions. It is set before the launch ends.
- **FR-002**: Each type has a category, a thread and a stable identifier. A new one replaces the old one.
- **FR-003**: A pure function compares two states and returns the events. `--selftest` checks it.
- **FR-004**: The first state after the launch makes no notification. It removes old ones that are
  not true now.
- **FR-005**: The daily mark is stored only after the system accepts the notification.
- **FR-006**: All new strings have the seven translations.

## Success Criteria *(mandatory)*

- **SC-001**: Each notification opens the correct place, and the actions work.
