# Tasks

- [x] T001 Measure bash, with a self-check on a known script (FR-001, FR-002)
- [x] T002 Measure the Swift helpers and the app (FR-001)
- [x] T003 Measure the perl hook (FR-001)
- [x] T004 `tests/coverage.sh`: the report, the lines without tests, the limit (FR-003..FR-005)
- [x] T005 The CI job (FR-005)
- [x] T006 Tests for the important gaps (FR-006)
- [x] T007 Two runs agree; a removed test makes the script red (SC-001, SC-002)
- [x] T008 The links of Passwords: an own temporary file for each process, no write without a link
      (FR-007). This was also the cause of the unstable check "names cache: updated by rm"
- [x] T010 `secret passwords` on macOS 15: the path of the temporary folder was read after its memory was
      free, so the browser never started (FR-008). The new tests found it in CI
- [x] T009 The first run of the job `coverage` on GitHub: green on 2027-01-02, 67.9 %. It is not a
      required check: the owner decides that later, when GitHub has enough macOS machines

## Results, 2027-01-01

Two runs gave the same lines. Without `tests/parts/passwords.sh` the script fails. Lines before and
after: `helper/passwords` 30.5 to 96.9 %, `install.sh` 57.2 to 92.8 %, `bin/secret` 93.2 to 96.4 %.
The logic of the command and the helpers is at 92 % or more. The total is 68.0 %: the windows of the
app have almost no tests.
