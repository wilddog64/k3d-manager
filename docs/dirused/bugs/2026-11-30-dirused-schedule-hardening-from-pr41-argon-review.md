# Bug: scheduled purge hardening gaps found by the PR #41 Argon review (parent ACL, live untrust, attribute rights, reparse in TryDirect)

**Status:** OPEN — captured 2026-11-30, not triaged
**Priority:** P3 — defence in depth; each gap needs a second weakness (a trusted account turning hostile, or a racing file swap) and the run still hash-checks the program and list and re-runs the ancestor trust check
**Introduced by:** dirused v0.0.28 (M10b, `748a01d0`) and `febd749` (TryDirect)
**Should have been caught by:** review
**Introducing change reviewed:** yes (Argon, after merge — PR #41 merged before the review was read)
**Waiting on:** operator decision — since 2026-11-30 (triage; target v0.0.29)
**Severity:** low
**Filed:** 2026-11-30
**Detected by:** blind Argon review `dirused-pr41-review-argon` (`gemini-4-argon-medium`), brief `docs/plans/review-dirused-v0.0.28-pr41.md`; findings 1–2 confirmed by Claude in `origin/main`
**Prior art:** `ls docs/dirused/bugs/*schedule*` — none on these points; `make find-similar-docs` not run
**Affected:** `src/Dirused.Common/SchedulePlans.cs:20`, `src/Dirused.Common/PlanRunner.cs:91`, `src/Dirused.Common/AclRights.cs:5-19`, `src/Dirused.Core/Scanner.cs` (`TryDirect`)

## Findings (Argon verdict NEEDS FIXES; no blocker)

1. **Parent folder ACL not re-checked (confirmed).** `IsIntact` checks `%LOCALAPPDATA%\dirused` for a reparse point but leaves
   it out of the owner/user-only ACL loop (`paths` starts at `root`). `/schedule` secured it at schedule time. Fix: add
   `parent` to `paths`; test: a foreign Allow ACE on the parent makes `/list` show the plan as not intact and `/runplan` refuse.
2. **Untrust after scheduling does not apply (confirmed).** `/runplan` builds `trusted` from the `plan.txt` snapshot, not
   intersected with the live trust store, so `/schedule /untrust X` does not stop an already scheduled run trusting X.
   Fix: intersect with `s.Trust.Load()`; test: schedule with X trusted, untrust X, run refuses on X's ancestor ACE.
3. **`FILE_WRITE_ATTRIBUTES` (0x100) / `FILE_WRITE_EA` (0x10) not treated as write** in `AclRights.FromMask`. Impact at most
   a skipped file (set read-only). Fix: map them to write for leaf checks; tests in `AclRightsTests`.
4. **`TryDirect` does not reject a reparse point** (`FILE_ATTRIBUTE_REPARSE_POINT` 0x400) if the entry was swapped after the
   listing; it would report the link's own size. Fix: `(attrs & (0x10 | 0x400)) != 0` → false; test with a fake reader.
5. nit: an unknown zone after `/schedule <time>` (e.g. `EST`) gives the `/fromlist` combination error, not the time/zone
   error (current test `ScheduleTests.cs:52` pins the fallback).
6. nit/tests: no test fails if `TryDirect`'s directory guard is removed; no long-path (>260) held-file stale-size case.

Argon also said no new test needs admin rights; that is wrong for the suite as a whole (2026-11-30 VM: 7 Windows tests
fail as a standard user, identically on pre-fix — service control, admin share, UNC, remote). Not a v0.0.28 regression.
