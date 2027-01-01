# Implementation Plan: the store and Touch ID in bad conditions

**Spec**: `specs/052-store-hardening/spec.md`

## Changes

- `helper/store/main.swift`: `readVaultFile` accepts only `ENOENT` as "no file". `writeFile` syncs with
  `F_FULLFSYNC`. `readLine` has a time limit in the agent. `agentIsOurs` checks the peer by its audit
  token and the designated requirement of this helper. `endInAgent` is the one path of `lock`,
  `revoke` and `yolo-off`. `spawnAgent` gives an own environment and closes other files.
  `requireOwnPublicKeys` compares the public keys.
- `helper/secret-auth.swift`: `checkUserName`, a limit for grace, one function for a new policy key.
- `helper/store/build.sh`: a message when the certificate does not sign.

## Decisions

- The check of the peer is only before a value goes out. After an update, an old agent can still run
  with another signature. It gets no new value, and the next read asks for Touch ID.
- The public keys are checked at Touch ID and not at each write: a write must work with a locked
  screen, and nobody tested the load of a Secure Enclave key there.

Probe 2026-12-31, macOS 27.3: the public keys of a P-256 and an ML-KEM-768 key with `.userPresence` come
back from `dataRepresentation` without a question.

## Behavior changes (constitution V)

- `touchid grace N` with N over 3600 fails in the file keychain. A larger old value counts as 3600.
- `lock`, `lease --revoke` and `yolo off` fail when an agent runs and does not answer.

## Constitution check

No new window, no new dependency. No other deviation.
