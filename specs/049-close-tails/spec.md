# Feature Specification: close the open checks and refresh the screenshots

**Feature Branch**: `docs/049-close-tails`
**Created**: 2026-12-18
**Status**: Implemented 2026-12-18. The checks that need the owner are listed below.

## Goal

- The README screenshots show the interface of 044 (SecretBar 1.13), in English, with demo data.
- Each open task that the agent can check without the owner is checked and ticked with a date.
- The open tasks that need the owner (Touch ID, a locked screen, a real Safari session, a real
  site, a backup password) are listed in one place.

## Requirements

- **FR-001**: `docs/img/` holds the new pictures from `SecretBar --snapshot` (menu, quick search,
  editor) and a window capture of `SecretBar --demo` (main window). Old pictures that README does
  not use are removed.
- **FR-002**: Only demo data goes into the pictures: no real secret name.
- **FR-003**: A task is ticked only after a check, with the date and what was checked.

## Checks for the owner

Each needs the owner at the Mac. They stay open in their own `tasks.md`.

| Feature | Task | What to do |
|---|---|---|
| 002 | T012 | Tab after `secret ` in the own terminal |
| 003 | T004 | `secret export`: the password dialog |
| 004 | T008, T009 | Touch ID on a locked keychain, Touch ID on this Mac |
| 007 | T014 | SC-004 on the own keychain |
| 010 | T013, T009 | `secret run` 15 minutes after Touch ID; a screen lock ends the grace |
| 012 | T010 | All actions of the menu bar app on the real store |
| 013 | T008 | A backup after the `.env` move |
| 019 | T005 | "New secret" in the menu bar window, then "Save": the clipboard holds `secret:NAME` |
| 021 | T007 | `secret gh` to a test repository |
| 026 | T018, T019, T020 | A lease over a screen lock, over a sleep, the lease line in SecretBar |
| 029 | T008 | `secret cookie ls` and `pull` with several Safari profiles |
| 031 | T006 | Two captures of the Safari extension into one secret |
| 035 | T008 | Spotlight or Shortcuts: "Search in SecretBar" |
| 041 | T018 | The YOLO switch with the real store |
| 043 | T007 | The notification permission, the banner, the actions |
| 047 | T006 | `cf_clearance` from Safari in the Orca browser on a real Cloudflare site |
| 048 | T003 | After the next `brew upgrade`, SecretBar shows no "does not exist" error |

019 T005: synthetic input of the agent does not reach the SwiftUI fields of the sheet, so the
agent cannot check it.
