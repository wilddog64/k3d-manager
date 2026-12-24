# Bug: wcb-capture filter and scan match only the first two JWT segments; the signature segment survives

**Status:** OPEN — captured 2026-11-30, not triaged
**Priority:** P3 (Neon 2026-12-05; was: P3 — defence in depth: no code path writes a JWT to an artifact today; the c8 child d spec scrubs full JWTs itself)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Defense-in-depth filter hygiene; no current code path writes a JWT into capture artifacts."
**Triage:** deferred to the P3 backlog, batched by file at a later groom — operator, 2026-12-05 ("approved"; Neon classification docs/reviews/2026-12-05-v149-bug-triage-neon-classification.md)
**Branch:** unplaced (P3 backlog)
**Introduced by:** `7d51ca09` (capture kit a1)
**Should have been caught by:** review
**Introducing change reviewed:** yes (both)
**Waiting on:** operator decision — since 2026-12-05
**Severity:** low
**Filed:** 2026-11-30
**Detected by:** Neon blind review of `docs/plans/web-console-b-capture-kit-d-c8-probe.md` (finding 12.3), checked by Claude
**Prior art:** `ls docs/bugs/*wcb*filter*`, `*jwt*` — none; `make find-similar-docs` not run
**Affected:** `scripts/lib/wcb_capture/filters.py:47,83`, `scripts/lib/wcb_capture/scan.py:14`

## What happens

`filters.py` replaces `eyJ[A-Za-z0-9_-]{10,}` with `<redacted:token>` and `scan.py` flags the same pattern. A JWT is
`header.payload.signature`; the pattern has no `.`, so the header and the payload are each replaced and `.<signature>`
stays in the text, and the scan passes it.

## Fix direction (for triage, not a spec)

Match the whole token, `eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]*`, before the single-segment pattern in both
files, with a test that a full three-part JWT leaves no segment behind.
