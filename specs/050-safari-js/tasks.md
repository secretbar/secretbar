# Tasks: JavaScript from Apple Events in Safari

**Input**: `specs/050-safari-js/` (spec.md, plan.md)

- [x] T001 Constitution 3.3.0: principles I and II name `secret safari`
- [x] T002 `bin/secret`: the runner, `safari fill`, `safari fetch` (FR-001, FR-002, FR-004 to FR-007)
- [x] T003 `bin/secret`: `cookie pull --all --tab` (FR-003)
- [x] T004 `app/SecretBar`: two windows and their translations (FR-008)
- [x] T005 `hooks/claude-pretooluse.sh`: the rules for `osascript` and `defaults` (FR-009)
- [x] T006 Help, completion, README, README.ru, `docs/claude-md-secrets.md` (FR-010)
- [x] T007 `tests/run.sh`: a fake Safari, the hook rules, YOLO. All tests pass (755)
- [x] T008 Manual check with the real Safari on a local test page (SC-001)
  - 2026-12-29, Safari of macOS 27.3, a temporary keychain, the confirmation from the test variable:
    `fill` put the value into the field, and `ps` did not show it. `fetch` sent the HttpOnly cookie,
    and a POST body arrived. `cookie pull --tab` stored the cookie without HttpOnly only.
- [ ] T009 Manual check by the owner: a real login page, a real session and the two SecretBar windows
