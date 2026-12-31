# Feature Specification: the store and Touch ID in bad conditions

**Feature Branch**: `fix/052-store-hardening`
**Created**: 2026-12-31
**Status**: Implemented 2026-12-31, the manual check T006 is open

## Problem

A full read of `helper/store/main.swift` and `helper/secret-auth.swift` found ways to lose the store,
to lose leases, to get a value without a question and to keep a value longer than the owner wants.

## Requirements

- **FR-001**: A store file that cannot be read is an error. Only a missing file starts a new store.
- **FR-002**: A new store file is on the disk before it replaces the old one.
- **FR-003**: A new value goes to the agent only when the process behind the socket has the signature
  of this helper.
- **FR-004**: A client that goes away or stays silent does not end or block the agent. A failed write of
  the log does not end it. The log has a size limit.
- **FR-005**: `lock`, `lease --revoke` and `yolo off` succeed only when the values are out of the agent.
  An agent without its socket ends by itself.
- **FR-006**: The agent gets no open files and no variables of the command that started it.
- **FR-007**: The public keys of the store must belong to its Secure Enclave keys. `repair` and each
  Touch ID check it.
- **FR-008**: `repair` keeps the grace when the key item still opens. After `touchid pq`, no copy with
  the old keys stays.
- **FR-009**: File keychain: `write`, `attrs` and `delete` of the helper refuse the policy item. Grace is
  3600 seconds at most, as in the store.
- **FR-010**: A release build of the store helper has no test code. A test checks it.

## Known limits, not in this change

- File keychain: another program of the same user can overwrite the policy item with the keychain
  API, or a value (the helper then still counts it as its own). macOS gives no protection for it.
  The Secure Enclave store does not have this problem.
- The query for the key item names no keychain. An attacker who changes the search list of keychains
  could put another item first. FR-007 stops the use of a foreign public key.
- While a Touch ID window is open, the agent does not serve other requests.
- File keychain: a crash between the delete and the rename in `write` leaves the value as `NAME#new`.
- Values in the memory of the agent are released, but not filled with zeros.
