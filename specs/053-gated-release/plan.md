# Implementation Plan: a release waits for the tests, and a broken build is red

**Spec**: `specs/053-gated-release/spec.md`

## Changes

- `ci.yml` is also a reusable workflow. It no longer starts on a push to `main`: `release.yml` calls it
  there, so the tests run once for each commit.
- `release.yml`: the job `ci` comes first. The job `test-release-pr` starts `ci.yml` by hand
  (`workflow_dispatch`) on the branch of the release pull request. GitHub allows this for `GITHUB_TOKEN`.
- `tests/run.sh` is the runner. `tests/parts/*.sh` has the checks in four files with no change of the
  checks, `tests/lib.sh` has the common start. Each file has its own keychain and folder.

## Constitution check

`tests/run.sh` stays the one command for all tests. No deviation.
