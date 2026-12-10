# Tasks: a secret in the Passwords app

**Input**: `specs/046-passwords-sync/` (spec.md, research.md, plan.md)

<!-- STE deviation: spec-kit task lines keep the file, the action and the conditions in one item. -->

- [x] T001 Research and probes of the ways to write to Passwords (`research.md`)
- [x] T002 Constitution 3.2.0: principles I, II, III for `secret passwords`
- [ ] T003 [US1] `helper/passwords/extension/`: `manifest.json`, `bridge.js` (pairing, push, compare, take)
- [ ] T004 [US1] `helper/passwords/main.swift`, `build.sh`: browser check, temporary profile, DevTools pipe, code command, cleanup
- [ ] T005 [US1] [US2] `bin/secret`: `passwords push|status|ls|forget`, `__passwords-code`, links, log, help
- [ ] T006 [US4] `bin/secret` and the helper: `passwords pull`
- [ ] T007 [US3] `bin/secret`: `mv` and `rm` change the links
- [ ] T008 `hooks/claude-pretooluse.sh`: direct calls of `secret-passwords`, `SECRET_PASSWORDS_HELPER`, `SECRET_PASSWORDS_CODE` (FR-007)
- [ ] T009 SecretBar: the window `passwords`, the log names, seven translations
- [ ] T010 `install.sh`: build of the helper, and `completions/_secret`
- [ ] T011 `tests/run.sh`: checks of T003 to T010 on a fake helper and the test build. All tests pass
- [ ] T012 `tests/passwords-live.sh`: a live run only with `SECRET_PASSWORDS_LIVE=1`
- [ ] T013 `README.md`, `README.ru.md`, `docs/claude-md-secrets.md`
- [ ] T014 Manual check: `push`, `status`, `pull` against the real Passwords with a test secret, the code window, Cancel
