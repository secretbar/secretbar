# Tasks: SecretBar keeps working after brew upgrade

- [x] T001 `app/SecretBar/Model.swift`: `Paths.rootOf(link:)` reads the first link only (FR-001, FR-002)
- [x] T002 `tests/run.sh`: the 048 block compiles `rootOf` and checks a brew link, a relative link and a plain file (FR-003)
- [ ] T003 Manual check: after the next `brew upgrade`, SecretBar shows no "does not exist" error without a restart
