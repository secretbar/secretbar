# Feature Specification: a cookie jar in the Orca browser

**Feature Branch**: `feat/047-orca-cookies`

**Created**: 2026-12-14

**Status**: Implemented 2026-12-14, tests/run.sh 705 pass, the check T006 on a real Cloudflare site is open

**Input**: The owner said: "secret cli must take all cookies, also `cf_clearance`, into the Orca
browser". Orca is the agent IDE. Its embedded browser is Electron (Chromium). An agent uses it
with `orca goto`, `orca click` and the like.

## Research (2026-12-14, Orca 1.4, macOS 27.2)

- `orca cookie set --name N --value V ...` keeps all attributes, but the value is in `argv`.
  Principle I forbids it: `ps` shows `argv` to each process of the user, also to the agent.
- `orca exec --page ID --command "cookies set --curl FILE"` (agent-browser) reads the cookies from
  a JSON file. Only the file path is in `argv`. A test with fictional cookies on `example.com`
  showed that name, value, domain, path and Secure stay. HttpOnly and the expiry do not stay: each
  cookie becomes a session cookie that the JavaScript of the page can read. A leading dot of the
  domain does not stay.
- `orca cookie import --from safari --domain D` reads Safari itself, with an approval in Orca. It
  does not see the session cookies that only the Safari extension captures.
- Cloudflare binds `cf_clearance` to the User-Agent and the IP address. The Orca browser sends
  `... Chrome/156 Electron/45 Safari/537.36`. `orca set headers --page ID --headers JSON` with
  `User-Agent` changes the header of each request of the page: `httpbin.org/headers` showed the
  Safari value. `navigator.userAgent` in JavaScript does not change.
- The TLS fingerprint of Chromium is not that of Safari. A site can refuse `cf_clearance` for this
  reason. Only a real site behind Cloudflare can show it. The owner checks it after the release.

## Decisions

- The owner chose the file and the Safari User-Agent (2026-12-14).
- The source is a cookie jar in the store (`cookie pull --all`, `cookie import`, the Safari
  extension). A secret with one cookie value has no domain or path, so the command refuses it and
  tells how to store a jar.
- The jar goes to a JSON file with mode 600 in a private temp folder. The command deletes it right
  after `orca exec`, also on an error or a signal.
- If the jar has `cf_clearance`, the page gets the User-Agent of the installed Safari. `--ua STRING`
  gives another value. `--ua keep` keeps the User-Agent of Orca.
- Without `--page`, the command opens a new Orca tab on `https://DOMAIN/` of the jar. It loads the
  cookies and the header and loads the page again, so the first request with the cookies is the
  reload.
- The hook stops three ways of the agent to read cookies from the Orca browser. They are
  `orca cookie get`, `orca exec ... cookies` without `set` or `clear`, and `document.cookie` in
  `orca eval` or `orca exec`.

<!-- utr-100: 8.2 — heading set by the spec-kit template -->
## User Scenarios & Testing *(mandatory)*

### User Story 1 - A Cloudflare session in Orca (Priority: P1)

The owner passed the Cloudflare check in Safari. The agent stores the jar with
`secret cookie pull shop.example --all --as SHOP_COOKIES` and runs
`secret cookie orca SHOP_COOKIES`.

**Acceptance Scenarios**:

<!-- STE deviation: spec-kit Given/When/Then scenarios keep the condition in the middle. -->

1. **Given** a jar with `cf_clearance`, **When** `cookie orca` runs, **Then** Orca gets each cookie
   of the jar from a file, the page gets the Safari User-Agent, and the command prints the page ID,
   the number of cookies and the User-Agent.
2. **Given** the same run, **When** the command ends, **Then** the temp file does not exist, and no
   cookie value was in `argv` or in the output.
3. **Given** a secret that is not a jar, **When** `cookie orca` runs, **Then** the command stops
   with a hint to `cookie pull DOMAIN --all`, and Orca gets nothing.

### User Story 2 - The agent does not read the values back (Priority: P1)

**Acceptance Scenarios**:

<!-- STE deviation: spec-kit Given/When/Then scenarios keep the condition in the middle. -->

1. **Given** the hook, **When** the agent runs `orca cookie get`, `orca exec --command "cookies"`
   or `orca eval --expression "document.cookie"`, **Then** the hook stops the command.

## Requirements *(mandatory)*

- **FR-001**: `secret cookie orca SECRET [--page ID] [--ua safari|keep|STRING]`. It reads SECRET
  with Touch ID (or a lease, or YOLO) like each read, and writes the audit line `cookie SECRET orca`.
- **FR-002**: The values go only through a pipe and a mode 600 file. The file is deleted on each
  exit path.
- **FR-003**: Each cookie of the jar goes to Orca with name, value, domain, path, Secure,
  HttpOnly and expiry in the file. The command tells that Orca keeps them as session cookies
  without HttpOnly.
- **FR-004**: With `cf_clearance` in the jar and no `--ua keep`, the page gets the User-Agent of
  the installed Safari, or `--ua STRING`.
- **FR-005**: If `--page` is absent, the command opens a new tab on `https://DOMAIN/`. DOMAIN is
  the shortest cookie domain of the jar, with the leading dot removed. At the end, the page loads
  again.
- **FR-006**: The command finds Orca from `ORCA_CLI_COMMAND`, then `orca` in `PATH`. Without Orca,
  it stops before it reads the secret.
- **FR-007**: The hook rules of User Story 2. Help, completion, README, README.ru and
  `docs/claude-md-secrets.md` tell the command.
- **FR-008**: `tests/run.sh` checks FR-001 to FR-007 with a stub of `orca` and fictional cookies.

## Success Criteria *(mandatory)*

- **SC-001**: One command moves a stored jar into an Orca tab. No value is in `argv`, the output or
  a file that stays.
