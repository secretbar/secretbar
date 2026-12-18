# Implementation Plan: close the open checks and refresh the screenshots

**Spec**: `specs/049-close-tails/spec.md`

- Pictures: `SecretBar --snapshot DIR -AppleLanguages (en)` for the light and dark theme; the main
  window from `SecretBar --demo` with `screencapture -l WINDOW`. The offscreen render of the main
  window leaves the sidebar empty, so the window capture replaces it.
- Checks: `SecretBar --demo` with the accessibility tree (Orca computer use and AXUIElement), the
  workflow runs with `gh run list`.
- No code changes. No deviation from the constitution.
