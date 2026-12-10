# Tasks: a secret in the Passwords app

**Input**: `specs/046-passwords-sync/` (spec.md, research.md, plan.md)

<!-- STE deviation: spec-kit task lines keep the file, the action and the conditions in one item. -->

- [x] T001 Research and probes of the ways to write to Passwords (`research.md`)
- [x] T002 Constitution 3.2.0: principles I, II, III for `secret passwords`
- [x] T003 [US1] `helper/passwords/extension/`: `manifest.json`, `bridge.js` (pairing, push, compare, take)
- [x] T004 [US1] `helper/passwords/main.swift`, `build.sh`: browser check, temporary profile, DevTools pipe, code command, cleanup
- [x] T005 [US1] [US2] `bin/secret`: `passwords push|status|ls|forget`, `__passwords-code`, links, log, help
- [x] T006 [US4] `bin/secret` and the helper: `passwords pull`
- [x] T007 [US3] `bin/secret`: `mv` and `rm` change the links
- [x] T008 `hooks/claude-pretooluse.sh`: direct calls of `secret-passwords`, `SECRET_PASSWORDS_HELPER`, `SECRET_PASSWORDS_CODE` (FR-007)
- [x] T009 SecretBar: the window `passwords` (six cells for the code, the sixth digit sends it), the log names, seven translations. Checked 2026-12-10 by key events to the window: digits, Backspace, Esc
- [x] T010 `install.sh`: build of the helper, and `completions/_secret`
- [x] T011 `tests/run.sh`: checks of T003 to T010 on a fake helper and the test build. All tests pass
- [x] T012 `tests/passwords-live.sh`: a live run only with `SECRET_PASSWORDS_LIVE=1`. Run 2026-12-10: 4 passed (push, status in sync, pull, no value in the log). The first run found that the helper of macOS stops when a message has no `url`
- [x] T013 `README.md`, `README.ru.md`, `docs/claude-md-secrets.md`
- [x] T014 Manual check: `push`, `status`, `pull` against the real Passwords with a test secret, the code window, Cancel. Done 2026-12-10: `pull` with a temporary keychain (T012), the window with key events (T009), `push` (updated) and `status` (in sync) with the Secure Enclave store after `brew install` of 1.12.0; the test secret is removed
