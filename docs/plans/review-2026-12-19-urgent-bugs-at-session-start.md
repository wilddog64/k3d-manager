# Blind review brief — open P0 and P1 bugs raised at session start (rev 1)

**Status:** review brief, 2026-12-19
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`, read only
**Intent approved:** operator, 2026-12-19
**Intent approval words:** "yes" (operator, 2026-12-19, to writing the spec; spec reviews start without a separate go)
**Note:** review only; the spec's own evidence intents go to the operator after this review.
**Reviewer role:** blind, read-only; do not read other reviewers' output or `memory-bank/`; change no files

## What to review

Spec: `docs/bugs/2026-12-19-open-p0-and-p1-bugs-not-raised-at-session-start.md`.
Code: `.claude/settings.json`, `.claude/hooks/`, `scripts/lib/hermes/prior_art.py`, `bin/k3dm-codex-dispatch` (`open`, `start`), `docs/bugs/` headers.
That such a check is wanted, and that a P0 without a fix comes before other work, are the operator's decisions; do not report them.

## Questions

1. Is there an open P0 or P1 in `docs/bugs/` today, or a plausible header form, that the rules would miss or show wrongly?
2. Can the fix state be wrong: a bug shown as being fixed when nobody is, or the reverse (landed part, exited build, second child)?
3. Can the check fail silently, delay or block a session start, or print free text from a doc?
4. Does importing `hermes.prior_art` have a side effect or a cost at session start, or break under the system Python?
5. Are tests and mutants sufficient for every `must_not`? Missing files, contract readers or existing tests that pin `.claude/settings.json`?

## Files

- `docs/bugs/2026-12-19-open-p0-and-p1-bugs-not-raised-at-session-start.md` (read only)
- all code named above (read only)

## Output

A verdict (READY / READY WITH FIXES / NOT READY), then numbered findings, each with severity (blocker / should / nit),
file:line, the problem, and a concrete fix. No praise, no restating the spec.
