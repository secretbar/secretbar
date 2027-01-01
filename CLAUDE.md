# SecretBar: rules for work on this repository

The rules for work with secrets are in `docs/claude-md-secrets.md`. `./install.sh --claude-hook`
imports them into `~/.claude/CLAUDE.md`.

## How to make a change

- Every change goes through spec-kit. Read `.specify/memory/constitution.md` first.
  Make a new folder `specs/NNN-slug/` with `spec.md`, `plan.md` and `tasks.md`. Point
  `.specify/feature.json` at that folder.
- Tick a task only after you check the code. A manual check gets a date in `tasks.md`.
- Run `tests/run.sh` before each commit. All checks must pass. The tests use a temporary
  keychain and a test build of the helpers. They do not touch the real store.
- `tests/coverage.sh` measures the line coverage (Xcode, bash 5 and shfmt). CI compares it with
  `tests/coverage.min`. Raise the limit when you add tests.
- Use Conventional Commits.

## What goes into the repository

The repository is public. Put only fictional data into files, tests, demo data and commits. Use
projects like `shop`, `billing`, `etl` and `wiki`. Do not write these items:

- the names of real secrets from `secret ls`.
- the names of work projects, hosts or companies.
- personal paths and work email addresses.

## Layout

- `bin/secret`: the command, one bash 3.2 file.
- `helper/secret-auth.swift`: the Touch ID helper for the file keychain.
- `helper/store/`: the helper of the Secure Enclave store. `bin/secret` calls it. The hook stops
  direct calls.
- `app/`: SecretBar, the menu bar app. It needs Xcode.
- `hooks/claude-pretooluse.sh`: the PreToolUse hook. `hooks/install-claude.sh` adds the hook and
  the rules import to `~/.claude`.
- `docs/img/`: screenshots for README. The website is the repository
  `github.com/secretbar/secretbar.github.io` (https://secretbar.github.io).
- `install.sh`: the install from a clone. The Homebrew formula is in
  `github.com/secretbar/homebrew-tap`.

## Release

release-please makes the releases. Do not push a tag by hand.

1. Commits `feat` and `fix` in `main` open or update the release pull request (version and
   `CHANGELOG.md`).
2. Merge the release pull request. The workflow `release.yml` makes the tag `vX.Y.Z`, the GitHub
   Release, and updates `url` and `sha256` in the tap with the deploy key in the secret `HOMEBREW_TAP_DEPLOY_KEY`.
3. The CI of the tap runs `brew install`, `brew test` and `brew audit --strict`.

## Language

Everything in the repository is in English: specs, the constitution, README, comments. The
interface of SecretBar (`app/SecretBar/Localizable.xcstrings`), the Safari extension
(`app/extension/_locales`) and the website have the translations ru, de, fr, es, it, pt-PT and pl.
A new interface string gets all seven translations in the same change. `tests/run.sh` checks it.
`README.ru.md` is a translation of README. The messages of the command `secret` stay in English.
