# Tasks: a release waits for the tests, and a broken build is red

- [x] T001 `tests/run.sh`, `tests/lib.sh`, `tests/parts/`: the same 802 checks in four files (FR-005)
- [x] T002 The runner fails on a build error: checked with a broken cookies helper (FR-004)
- [x] T003 `ci.yml`: lint job, reusable, the extension (FR-006)
- [x] T004 `release.yml`: order of the jobs, hash, host key (FR-001, FR-003)
- [x] T005 `release.yml`: checks for the release pull request (FR-002)
- [ ] T006 The first push to `main` and the first release pull request show the new order
