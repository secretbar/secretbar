# Implementation Plan: JavaScript from Apple Events in Safari

**Spec**: `specs/050-safari-js/spec.md`

## Technical Context

- `bin/secret`, `safari_js MODE SITE`: it reads the parameters as JSON on stdin, puts them before
  the runner and sends the whole script to `osascript -l JavaScript` on stdin. The runner finds the
  tab: the current tabs first, then the others. It calls `doJavaScript` and prints one JSON object.
- The code for the page is one function with the modes `probe`, `fill`, `fetch` and `cookies`. The
  first step in each mode is the check of `location.host` and `location.protocol`.
- `fill` uses the native setter of `value`, so that frameworks with their own setter see the
  change. Then it sends `input` and `change`.
- `fetch` uses a synchronous `XMLHttpRequest`. The page checks that the origin did not change.
- `cookie pull --all --tab` adds rows to the jar of `secret-cookies`: the host of the tab, path `/`,
  no expiry.
- `app/SecretBar/Dialog.swift`: the kinds `safari-fill` and `safari-fetch`.
- `tests/run.sh`: the test variable `SECRET_SAFARI_OSA` names a stub. The stub puts a fake Safari
  and a fake page before the script and runs the real `osascript`. So the tests run the real code
  and send no Apple event.

## Constitution Check

- I. The value does not go out: **changed in 3.3.0**, see below.
- II. The person confirms: a window for each `fill` and `fetch`, as for `secret gh`.
- III. Only what macOS has: `osascript` and `perl`.
- IV. Tests on a temporary store with a fake Safari. The live check is manual.
- V. Compatibility: a new command and a new flag.

## Complexity Tracking

| Deviation | Why | Simpler way refused because |
|---|---|---|
| I: `fill` gives the value to a page | the owner asked for it | the clipboard shows the value to each app and to the agent |
| II: `fetch` acts with the session of the person | the owner asked for it | a window for each run keeps the choice with the person |
