# Feature Specification: a release waits for the tests, and a broken build is red

**Feature Branch**: `ci/053-gated-release`
**Created**: 2026-12-31
**Status**: Implemented 2026-12-31, the first release run (T006) is open

## Problem

- `release.yml` did not wait for CI. Version 1.13.1 was out in 30 seconds, its tests took 15 minutes.
- GitHub starts no workflow for the release pull request, because `GITHUB_TOKEN` made it. The owner
  merged it past the required checks.
- A helper that does not compile only skipped its tests, and the result was green.
- `tests/run.sh` ran its sections one after the other.

## Requirements

- **FR-001**: On `main`, release-please, the attestation and the tap run only after green tests of the
  same commit.
- **FR-002**: The release pull request gets the required checks.
- **FR-003**: The tap gets the hash that the attestation covers. A missing deploy key is an error. The
  host key of GitHub is in the workflow.
- **FR-004**: `tests/run.sh` fails when a helper or SecretBar does not build with the tools here, when
  a test file stops early, and when checks are skipped without a known reason.
- **FR-005**: The test files run at the same time. No check is lost.
- **FR-006**: CI runs shellcheck on the tests, actionlint, zizmor, and builds the Safari extension.
