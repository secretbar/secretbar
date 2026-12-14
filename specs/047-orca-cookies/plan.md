# Implementation Plan: a cookie jar in the Orca browser

**Spec**: `specs/047-orca-cookies/spec.md`

## Interface

```
secret cookie orca SECRET [--page ID] [--ua safari|keep|STRING]
```

Output on stderr: `orca: SECRET, N cookies to page ID`, then `orca: User-Agent of Safari X.Y` or
`orca: User-Agent kept`, then the note about HttpOnly and the expiry.

## Technical Context

- `bin/secret`, `cmd_cookie`, the new branch `orca`:
  1. Find Orca: `test_override SECRET_ORCA`, else `ORCA_CLI_COMMAND`, else `command -v orca`.
  2. `read_values "send the cookies of SECRET to the Orca browser" SECRET`, then `jar_rows`.
  3. A private folder from `mktemp -d` (mode 700) and `cookies.json` (umask 077). `perl` with
     `JSON::PP` (in the system perl) turns the Netscape rows into a JSON array. A trap deletes the
     folder.
  4. Without `--page`: `orca tab create --url https://DOMAIN/ --json`, the page ID from the JSON.
  5. `orca exec --page ID --command "cookies set --curl FILE" --json`.
  6. With `cf_clearance` and no `--ua keep`: `orca set headers --page ID --headers JSON`.
     The JSON has only the User-Agent, no value of a cookie.
  7. `orca reload --page ID --json`. Delete the folder.
- The Safari User-Agent: `Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15
  (KHTML, like Gecko) Version/X.Y Safari/605.1.15`, X.Y from `CFBundleShortVersionString` of
  `/Applications/Safari.app` (test override `SECRET_SAFARI_APP`).
- `hooks/claude-pretooluse.sh`: three rules (FR-007).
- `tests/run.sh`: a stub `orca` logs its `argv`, copies the JSON file that it gets, and answers
  with the JSON of Orca.

## Constitution Check

- I. The value of a secret does not go out: **deviation**, see below.
- II. The person confirms: the read asks Touch ID (or uses a lease or YOLO), like `run`.
- III. Only what macOS has: `perl` and `JSON::PP` are in macOS. Orca is a tool of the owner,
  outside the product, like `gh` for `secret gh`.
- IV. Tests on a temporary store with a stub `orca`.
- V. Compatibility: a new subcommand, no change of the old ones.

## Complexity Tracking

| Deviation | Why | Simpler way refused because |
|---|---|---|
| I: the cookie values go to a file (mode 600, private folder, deleted after the call) | agent-browser reads cookies only from a file or `argv` | `orca cookie set` puts each value in `argv` |
| I: the values go to a browser that an agent drives | the owner asked for it | the hook stops the direct reads (FR-007); `document.cookie` in a script of a page that the agent writes can still read them, because Orca keeps no HttpOnly |
| HttpOnly and the expiry do not stay in Orca | the file loader of agent-browser keeps name, value, domain, path and Secure only | the output tells it |
