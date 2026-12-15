# Implementation Plan: SecretBar keeps working after brew upgrade

**Spec**: `specs/048-stable-cli-path/spec.md`

## Change

`app/SecretBar/Model.swift`, `Paths.root`: a new `Paths.rootOf(link:)` reads the link with
`FileManager.destinationOfSymbolicLink(atPath:)` instead of `URL.resolvingSymlinksInPath()`.

## Constitution check

No new process, no value is read, no new interface string. No deviation.
