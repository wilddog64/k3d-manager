# Bug: a key can wait for the next key when the window changes its size at the same moment

**Status:** OPEN
**Priority:** P3
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-27 — agrees: "Rare simultaneous resize-and-key edge case delays one key until next input; no key is lost."
**Severity:** Low
**Waiting on:** operator decision — since 2026-12-24
**Introduced by:** pre-existing (crossterm 0.29.0)
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Prior art:** none by file name; the similar-docs search was not available (Keychain locked) — new
**Repo:** `wilddog64/t-rex` (private)

## What happens

A key and a new window size arrive in the same moment. t-rex sees the new size at once, and the key only when the next key comes. No key is lost.

## Evidence

- CI on Linux, `4b203e0`: the keys that the test sent together with a new size came more than 500 ms later, together with the next input. macOS was green.
- Source, crossterm 0.29.0, `src/event/source/unix/mio.rs`, `try_read`: the loop over the ready sources returns at the first event. If that is the size signal, the terminal input is not read, and the system reports it again only when more input comes. Read in the source, not reproduced alone.

## Done so far

The test `keys_during_the_check_are_dropped` sends the keys and the size apart, because it checks something else.

## Possible fix

Look for a crossterm version that reads both sources before it returns. Or: after a size event, t-rex reads the terminal once more itself.
