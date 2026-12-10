# Implementation Plan: a secret in the Passwords app

**Spec**: `specs/046-passwords-sync/spec.md`. **Research**: `research.md`.

## Interface

```
secret passwords push NAME [--site SITE --user USER]   create or update, remember the link
secret passwords push --all                            all linked secrets, one code
secret passwords status [NAME...]                      in sync / differs / missing, exit 1 if not all in sync
secret passwords pull NAME [--site SITE --user USER]   Passwords → store
secret passwords ls                                    the links, no values, no code
secret passwords forget NAME                           remove the link, the item stays
```

Reasons:

- One group `passwords`, like `cookie` and `lease`: the subcommands share the browser, the code and
  the links.
- `push` and `pull` tell the direction. A sync in both directions is not safe. The protocol gives
  no change date, so the command cannot find the newer side.
- `status` compares inside the extension and returns only `same: true|false`. A diff of values
  needs the values in the output, so the command shows only the result.
- The link stores SITE and USER, so the next `push` and `status` need only the name.
- No `--title`: the helper ignores a title (R5). An error tells it, so that the user does not
  expect it.
- No `delete`: the protocol has none (R5).

## Technical Context

- `helper/passwords/extension/`: `manifest.json` with the public key of the iCloud Passwords
  extension (it gives the ID that the native host allows) and the permission `nativeMessaging`
  only. `bridge.js`: the client (R5). Its API for the helper: `hello`, `startPairing`,
  `finishPairing(code)`, `push(site, user, value)`, `compare(site, user, value)`,
  `take(site, user)`. `compare` returns `found` and `same`, no value. `take` is for `pull` only.
- `helper/passwords/main.swift` → `build/secret-passwords`, `helper/passwords/build.sh`:
  1. Find an accepted browser with `NSWorkspace.urlForApplication(withBundleIdentifier:)`. Check its
     signature with `SecStaticCodeCheckValidity` and the requirement
     `identifier X and anchor apple generic and certificate leaf[subject.OU] = TEAM`. Chromium-based
     only (the DevTools pipe): Chrome, Edge, Brave, Vivaldi, ungoogled-chromium, Helium.
  2. Make a temporary profile (mode 700) with a copy of the extension and
     `NativeMessagingHosts/com.apple.passwordmanager.json` for our ID.
  3. Start the browser with `posix_spawn`, fd 3 and 4 are the DevTools pipe. Flags: `--headless=new`,
     `--remote-debugging-pipe`, `--enable-unsafe-extension-debugging`, `--use-mock-keychain`,
     `--disable-breakpad`, `--disable-sync`, `--no-first-run`.
  4. `Extensions.loadUnpacked`, attach to the service worker, `Runtime.callFunctionOn` with the
     values as arguments.
  5. `hello`, `startPairing`, the code from the code command, `finishPairing`, the items.
  6. Stop the browser. Then remove the profile. Do this also on SIGINT and SIGTERM.
- Input of the helper: `secret-passwords push|status|pull --code-command PATH [--code-arg A]...`.
  stdin: one line for each item, `NAME TAB SITE TAB USER TAB HEX(VALUE)`. `pull` has no value.
  Output: `NAME TAB RESULT`, for `pull` `NAME TAB taken TAB HEX(VALUE)` to the pipe of `bin/secret`.
- The code command is `bin/secret __passwords-code ACTION NAMES`: terminal (hidden input) when
  there is one, else the window `passwords` of SecretBar, else `osascript`. `SECRET_NO_DIALOG=1`
  fails. The helper gives it `/dev/tty` as stdin when it can open it.
- After a write, the helper calls `compare` up to 5 times in 4 seconds. Not found: the result is
  `not stored` (R5: reserved domains).
- `bin/secret`: `cmd_passwords`, links in `$SECRET_PASSWORDS_LINKS` (default
  `~/.local/state/secret/passwords`), `cmd_mv` and `cmd_rm` change the links, help.
  `read_values` with the reason "send N secrets to Passwords".
- SecretBar: the window `passwords ACTION NAMES` in `Dialog.swift`, the log names of the three
  operations, translations in seven languages.
- `hooks/claude-pretooluse.sh`: `secret-passwords` only through `secret`,
  `SECRET_PASSWORDS_HELPER` and `SECRET_PASSWORDS_CODE` only in tests.
- `install.sh`: build of the helper. `completions/_secret`, `README.md`, `README.ru.md`,
  `docs/claude-md-secrets.md`.
- Tests: `tests/run.sh` with a fake helper (`SECRET_PASSWORDS_HELPER`) and a code from
  `SECRET_PASSWORDS_CODE`, both only through `test_override`. The test build of the helper checks
  the input and the browser check. `bridge.js`: syntax and the big number functions in
  JavaScriptCore (`osascript -l JavaScript`). `tests/passwords-live.sh` writes to the real
  Passwords only with `SECRET_PASSWORDS_LIVE=1`.

## Constitution Check

Constitution 3.2.0 (amended for this feature):

- I: the value goes on stdin to the helper, then over the pipe to the browser memory. The temporary
  profile does not keep it. `compare` returns no value. `pull` gives the value only to the pipe of
  `bin/secret`, which stores it.
- II: Touch ID for the read in the protected stores. The code of macOS for each run, typed by the
  human in a window that shows the names. YOLO does not remove the code.
- III: an installed accepted browser, only for `secret passwords`. `swiftc` builds the helper
  without a profile and without entitlements.
- IV: `tests/run.sh` uses a fake helper. The live test and the windows are manual checks.
- V: new commands only. `mv` and `rm` also move or remove a link.

## Complexity Tracking

| Deviation | Reason |
|---|---|
| A browser is a dependency of one command | The Passwords helper of macOS starts only under an accepted browser (R5) |
| The extension has the public key of the Apple extension | The native host allows only that ID. The key is public, it is in every copy of the extension |
| The value is in the memory of a browser process | The only way to the Passwords helper without Apple entitlements |
| The test entry stays in Passwords | The protocol has no delete. The live test prints what to delete by hand |
