# Implementation Plan: the hook, the installer, the extension and the bridge fail safely

**Spec**: `specs/055-hook-install-extension/spec.md`

## Changes

- `hooks/claude-pretooluse.sh`: one pattern for the start of a command and one for the folder of a program.
- `hooks/install-claude.sh`: `shlex.quote`, the target of a link, a new file and a rename.
- `install.sh`: `install_app`, the order of the steps. `app/build.sh --hash` and
  `app/extension/build.sh --hash` replace the copies of the hash command.
- `popup.js`: `mergeCookies`. `bridge.js`: `drop`.
- `helper/bridge/main.swift`, `helper/passwords/main.swift`, `bin/secret`.

## Constitution check

The hook gets no weaker rule. No deviation.
