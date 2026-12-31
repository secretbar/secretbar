# Feature Specification: JavaScript from Apple Events in Safari

**Feature Branch**: `feat/050-safari-js`

**Created**: 2026-12-29

**Status**: Implemented, the live checks of the owner are open (see `tasks.md`)

**Input**: The owner asked to support the Safari setting "Allow JavaScript from Apple Events".
The owner chose three uses: put a secret into a form, send a request from the session of Safari,
and take the cookies that JavaScript can read.

## Research (2026-12-29, Safari of macOS 27.3)

- With the setting on, `osascript` can run JavaScript in a tab of the real Safari
  (`do JavaScript` in the scripting dictionary). The setting is off by default.
- `osascript` reads the script from stdin. A value in the script is not in `argv`.
- JavaScript of a page does not see HttpOnly cookies. The Safari extension stays necessary for them.
- A request from the page carries the HttpOnly cookies. The browser adds them itself.
- `do JavaScript` does not wait for a promise. A synchronous `XMLHttpRequest` gives the answer in
  one call. The tab does not react during the request.
- The hook stopped `document.cookie` only for `orca`. The same read with `osascript` passed.

## Decisions

- The person turns the setting on. The command only tells where it is.
- The command never opens Safari and never opens a tab. The person opens the site and logs in.
- SITE is the exact host, with the port if it is not the default one. A subdomain is another site.
  The scheme is `https`. `http` passes only for `localhost` and `127.0.0.1`.
- The command finds the tab by its address. The code in the page checks the address again before it
  uses a value, because the tab can move to another site between the two steps.
- `fill` and `fetch` open a confirmation window for each run, like `secret gh`. YOLO removes it.
- `fill` does not send the form.
- There is no command that runs any JavaScript of the agent.

<!-- utr-100: 8.2 — heading set by the spec-kit template -->
## User Scenarios & Testing *(mandatory)*

### User Story 1 - Put a secret into a form (Priority: P1)

The login page of the shop is open in Safari. The agent runs
`secret safari fill SHOP_ADMIN_PASSWORD --site shop.example`.

**Acceptance Scenarios**:

<!-- STE deviation: spec-kit Given/When/Then scenarios keep the condition in the middle. -->

1. **Given** a tab with one visible password field, **When** the person confirms, **Then** the field
   has the value, and the page gets the events `input` and `change`.
2. **Given** no such tab, no field or several fields, **When** `fill` runs, **Then** the command
   stops before the window and before it reads the secret.
3. **Given** the tab moved to another site after the window, **When** the code runs in the page,
   **Then** the page does not get the value into a field, and the command fails.

### User Story 2 - A request from the session of Safari (Priority: P1)

The person is logged in on the site. The agent runs
`secret safari fetch --site shop.example /api/orders`.

**Acceptance Scenarios**:

<!-- STE deviation: spec-kit Given/When/Then scenarios keep the condition in the middle. -->

1. **Given** a tab of the site, **When** the person confirms, **Then** stdout has the body and
   stderr has the HTTP status. A status of 400 or more gives the exit code 1.
2. **Given** a path that leads to another origin, **When** `fetch` runs, **Then** no request goes out.
3. **Given** a request with a method and a body, **When** the window opens, **Then** it shows the
   method, the path, the header names and the start of the body.

### User Story 3 - Cookies that JavaScript can read (Priority: P2)

**Acceptance Scenarios**:

<!-- STE deviation: spec-kit Given/When/Then scenarios keep the condition in the middle. -->

1. **Given** a session cookie without HttpOnly, **When**
   `secret cookie pull shop.example --all --tab --as SHOP_JAR` runs, **Then** the jar has this
   cookie and the persistent cookies from the file of Safari.
2. **Given** a cookie name that is in the file, **Then** the jar keeps the row of the file, because
   it has the right domain, path and expiry.

### User Story 4 - The agent does not read the values back (Priority: P1)

**Acceptance Scenarios**:

<!-- STE deviation: spec-kit Given/When/Then scenarios keep the condition in the middle. -->

1. **Given** the hook, **When** the agent runs `osascript` with `do JavaScript` that reads cookies,
   the storage of the page or the value of a field, **Then** the hook stops the command.

## Requirements *(mandatory)*

- **FR-001**: `secret safari fill NAME --site SITE [--field CSS]`. Without `--field`, the page must
  have exactly one visible password field.
- **FR-002**: `secret safari fetch --site SITE [-X METHOD] [-H 'NAME: VALUE']... [--data-stdin] PATH`.
  PATH starts with one `/`. The request goes only to the origin of the tab.
- **FR-003**: `secret cookie pull DOMAIN --all --tab --as SECRET`. The output tells that HttpOnly
  cookies are not visible in the tab.
- **FR-004**: A value goes only through a pipe to `osascript`. It is not in `argv`, in the output or
  in a file.
- **FR-005**: The order of `fill` is: find the tab and the field, confirm, read the secret, put
  the value.
- **FR-006**: If the setting is off, or macOS refuses the automation of Safari, the command tells
  where the person allows it.
- **FR-007**: The access log gets `safari NAME fill SITE` and `safari - METHOD SITE/PATH`. The query
  part of the path does not go into the log.
- **FR-008**: The windows are in SecretBar with all translations, else in `osascript`.
- **FR-009**: The hook has the rules of User Story 4. It also stops a change of the Safari setting
  with `defaults write`.
- **FR-010**: Help, completion, README, README.ru and `docs/claude-md-secrets.md` tell the commands.

## Limits

- The page gets the value from `fill`, and its scripts can read it. The window names the site for
  this reason.
- The hook sees only the text of the command. A script in a file can still read the page.
- Fields in an `iframe` and in a shadow root are not found.
- The body of an answer is text. The agent sees all of it.

## Success Criteria *(mandatory)*

- **SC-001**: The three commands work with the real Safari on a local test page, and `ps` shows no
  value.
