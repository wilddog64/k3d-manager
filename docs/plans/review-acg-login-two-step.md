# Review: P1 fix spec — ACG auto-login two-step sign-in and form-scoped submit (blind spec review, read-only)

**Status:** REVIEW BRIEF — 2026-11-30 · reviewers: Fable (done, NEEDS FIXES, applied in rev 2), Neon (independent, blind; review rev 2)
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "go ahead" (reply to "approve Neon review" ask, after Fable review; spec is now rev 2)
**Role:** review — change no files; your last message is the review.

## What to review

`docs/bugs/2026-11-30-acg-login-two-step-identifier-first-form.md` — fix spec for lib-foundation's Pluralsight
login: new email selector arms, a two-step flow (email → Continue → password → Sign In) that still handles the old
one-screen form, a submit button scoped to the filled field's own form (the page-wide `SUBMIT_SELECTOR.first()` hits
the "A Cloud Guru credentials" banner), and offline Playwright fixture tests. The code is identical in k3d-manager's
subtree copy, so read it there. Repo rules: `docs/process/rules.md` (Acceptance block, Contract readers, Test
controls) and `CLAUDE.md`.

## Files

| File | Change |
|---|---|
| `docs/bugs/2026-11-30-acg-login-two-step-identifier-first-form.md` | read only (the spec) |
| `docs/bugs/2026-11-11-acg-auto-login-fails-without-recording-which-page-it-saw.md` | read only (parent; captures) |
| `scripts/lib/foundation/scripts/lib/acg/playwright/lib/pluralsight_login.js` | read only |
| `scripts/lib/foundation/scripts/lib/acg/acg_session_check.js` | read only |
| `scripts/lib/foundation/scripts/lib/acg/playwright/acg_pluralsight_login.js` | read only |
| `scripts/lib/foundation/scripts/lib/acg/tests/providers/pluralsight_login.test.js` | read only |
| `scripts/lib/foundation/scripts/lib/acg/tests/acg-restart.spec.js` | read only (fixture-test precedent) |

## Check, by reading the actual files (do not trust the spec's claims)

1. Does the fix cover both proven defects (email selector misses `input#email-address`; page-wide submit resolves to
   the banner)? Any other point in `loginWithPage` that breaks on the two-screen page (URL checks for `/id/signin` vs
   `/id`, `pageLooksLoggedIn`, MFA check timing, the 2 s waits)?
2. Is the single-screen vs two-screen decision (password visible within 1500 ms) sound? Could it fill the password on
   the wrong screen, or submit the email form twice?
3. Form-scoped submit with fallback that excludes `/a cloud guru|sso/i`: correct and testable? Does `_robustClick`
   still apply?
4. Acceptance: is every `must_not` red on pre-fix code as claimed? Is any test unable to fail? Is the one-step fixture a
   real positive control? Can the mocked-page unit tests (selector-string keyed `makePage`) express the form-scoped
   submit, or should those cases live only in the fixture specs?
5. Contract readers: any reader of the result reasons, `ACG_LOGIN_DIAG` fields or exports that the spec missed (the
   new `step=` field and `password_step_unavailable` reason)?
6. Anything a worker could get wrong (network in tests, credentials in logs, screenshot after a filled field).

## Report

Findings with severity (blocker / should-fix / nit), file:line, and the concrete fix; then a verdict (READY / NEEDS
FIXES). Under 500 words.
