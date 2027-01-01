# Implementation Plan: SecretBar does not overwrite a secret and tells the truth about access

**Spec**: `specs/054-app-truth/spec.md`

## Changes

- `bin/secret`: `set --new`, `gen -x`, the check of the `gh` flags.
- `Model.swift`, state: one source for the open state. `status` and `list` have a time limit. Only one
  status request runs at a time.
- `Model.swift`, files: the end of the logs is read in the background. References follow the rules of
  `parse_line`.
- `Dialog.swift`: labels, `plain()` for the text of the caller, the title of the button.
- `Settings.swift`: a binding that writes only on a choice.
- New strings get all seven translations.

## Constitution check

No value enters the app. No deviation.
