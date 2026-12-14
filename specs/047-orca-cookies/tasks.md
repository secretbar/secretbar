# Tasks: a cookie jar in the Orca browser

**Input**: `specs/047-orca-cookies/` (spec.md, plan.md)

- [x] T001 `bin/secret`: `cookie orca`, the JSON file, the tab, the header, the reload (FR-001 to FR-006)
- [x] T002 `hooks/claude-pretooluse.sh`: the rules for `orca cookie get`, `cookies`, `document.cookie` (FR-007)
- [x] T003 Help, completion, README, README.ru, `docs/claude-md-secrets.md` (FR-007)
- [x] T004 `tests/run.sh`: a stub `orca`, fictional cookies, the hook rules (FR-008). All tests pass (705)
- [x] T005 Manual check with the real Orca: fictional cookies and the header on `httpbin.org`
  - 2026-12-14, Orca with Electron 45, a temporary keychain: `httpbin.org/headers` showed both
    cookies and the Safari User-Agent. No `secret-orca.*` folder stayed.
- [ ] T006 Manual check by the owner: a real site behind Cloudflare
