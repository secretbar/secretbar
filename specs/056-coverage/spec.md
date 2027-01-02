# Spec: measured test coverage with a limit in CI

**Status:** done, except T009. **Created:** 2027-01-01

## Problem

The tests have more than 850 checks, but nobody knows which lines they do not run. An earlier count
of bash lines with a DEBUG trap was wrong, so there is no number. New code without tests is not seen.

## Requirements

- **FR-001** `tests/coverage.sh` runs the same test files and prints the coverage of each source
  file in lines: `bin/secret`, `install.sh`, `hooks/install-claude.sh`, the hook, each Swift helper
  and the app.
- **FR-002** The number is true. A line counts only if a test ran it, and the list of lines that can
  run comes from a parser, not from a guess. A self-check with a known script proves this.
- **FR-003** The measurement does not change the sources, `build/` or the normal test run. Test
  builds with coverage go to another folder.
- **FR-004** The report lists the lines that no test ran.
- **FR-005** `tests/coverage.min` has the lowest permitted value for each file. A lower value, or a
  file without a value, is an error. CI runs this on one system and shows the table in the summary.
- **FR-006** The largest important gaps get tests: first the paths that can lose or show a value.
- **FR-007** The tests do not change a file of the real install. Found during this work: `secret rm`
  in the tests rewrote the links file of the user, and commands at the same time could empty it.
  The command gets a safe rewrite, and `tests/run.sh` fails when such a file changes.
- **FR-008** `secret passwords` makes its temporary folder with each supported Swift. Found by the
  new tests: on macOS 15 the path was empty and the command failed.

## Out of scope

- The JavaScript of the extensions: its tests run in `osascript`, which has no coverage tool.
- The windows of SwiftUI: only the self-test of the app runs without a person. The value is shown.
- The check is not "100 %": the limit stops a decrease.

## Success criteria

- **SC-001** Two runs on the same code differ by less than one point for each file.
- **SC-002** A removed test makes the job red.
