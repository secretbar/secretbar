# Implementation Plan: Native notifications

**Branch**: `feat/043-native-notifications` | **Spec**: `specs/043-native-notifications/spec.md`

## Change

- `app/SecretBar/Notifications.swift` (new): `Notice` (identifier, thread and category of each
  type), `AccessEvent.changes(from:to:)` and `Notifier` (the delegate).
- `Notifier.post` reads the permission. With `notDetermined` it asks first. It returns true only
  after the system accepts the request.
- `Store.refreshStatus` gives the old and the new state to `AccessEvent.changes`. A failed
  status command makes no event.
- `SettingsView`: a section "Notifications" with two switches and the link to the system settings.
- The option `providesAppNotificationSettings` adds a button in the system settings. It opens
  the settings of SecretBar.

## Complexity Tracking

There are no deviations from the constitution.
