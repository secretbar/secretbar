# Feature Specification: SecretBar keeps working after brew upgrade

**Feature Branch**: `fix/048-stable-cli-path`
**Created**: 2026-12-15
**Status**: Implemented 2026-12-15

## Problem

SecretBar finds the command `secret` at start: it follows `~/.local/bin/secret` and takes the folder
two levels up as the root. It resolved all links. With Homebrew, the link goes to
`/opt/homebrew/opt/secretbar/libexec/bin/secret`, and `opt/secretbar` is a link to
`Cellar/secretbar/X.Y.Z`. So the root was the Cellar folder of one version. `brew upgrade` deletes
that folder, and a SecretBar that runs shows "File .../Cellar/secretbar/1.12.0/libexec/bin/secret
does not exist" until a restart.

## Requirements

- **FR-001**: SecretBar reads only the first link of `~/.local/bin/secret`. With Homebrew, the root
  is `$(brew --prefix)/opt/secretbar/libexec`, which stays after an upgrade.
- **FR-002**: A relative link resolves against the folder of the link. A plain file gives its own
  root. `SECRETBAR_ROOT` still overrides the root.
- **FR-003**: `tests/run.sh` compiles the path code of `Model.swift` and checks the three cases.
