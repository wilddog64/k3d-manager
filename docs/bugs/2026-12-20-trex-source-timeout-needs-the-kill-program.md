# t-rex: a source that takes too long is only stopped when `/bin/kill` exists

**Status:** OPEN — 2026-12-20 (Claude), found while proving the test scripts fix on Linux
**Priority:** P3 (proposed; Neon to classify)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Portability hygiene in minimal Linux containers; macOS and GitHub Ubuntu environments work normally."
**Severity:** Low
**Repo:** `wilddog64/t-rex` (private)
**Introduced by:** t-rex `b92ed09` (v0.0.1)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-20
**Prior art:** none by file name; find-similar-docs has no credential on m4

## What happens

`kill_group` in `src/source.rs` starts the program `/bin/kill` to stop a source and everything it started, and ignores a
failure. Small Linux systems do not have that program. There only the source itself is stopped; a program it started lives
on and keeps the output open, so the read ends when that program ends by itself.

Seen 2026-12-20 in `rust:1-slim`: `source_times_out_and_kills_the_group` took 30 s in place of about 1 s, with the old and
the new test scripts. macOS and GitHub's Ubuntu machines have the program; the test passes there.

A second way to the same fault, 2026-12-20, `ubuntu:24.04` with `kill` from procps-ng 4.0.4: with process numbers up to
about 60, as in a container that has just started, the test is red 5 of 5 times; above 500 it is green 5 of 5 times, with
the old and the new test scripts. Probable reason, not proven: the program reads `-<small number>` as a signal and not as a group.

## Possible fix

Use `killpg` from the `nix` crate, as `src/server/session.rs` already does, and no outside program. The existing test in a
container without `/bin/kill` shows it: red today, green after.
