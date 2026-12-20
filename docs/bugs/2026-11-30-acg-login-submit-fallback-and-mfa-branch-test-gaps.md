# Bug: ACG login (lib-foundation v0.5.14) — form-without-submit fallback and MFA early exit untested; type="button" sign-in form can lose to an earlier form

**Status:** OPEN — captured 2026-11-30, not triaged
**Priority:** P3 (Neon 2026-12-05; was: P3 — test gaps plus one page shape Pluralsight does not use (both live submits are `type="submit"`, capture `~/.local/sh)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Mostly test coverage gaps and a hypothetical button shape not seen on the live page."
**Triage:** lib-foundation next release, ACG Playwright batch — operator, 2026-12-05 ("approved"; Neon classification docs/reviews/2026-12-05-v149-bug-triage-neon-classification.md)
**Branch:** lib-foundation next release branch
**Introduced by:** lib-foundation `d5bf2b4` (release/v0.5.14; findings 1, 2) and `43ee50c` (findings 3, 4)
**Should have been caught by:** review
**Introducing change reviewed:** yes (Argon)
**Waiting on:** dispatch — since 2026-12-05
**Severity:** low
**Filed:** 2026-11-30
**Detected by:** Argon blind delta re-review of lib-foundation PR #98 (`v1470-libf-v0514-rereview-argon`, brief `docs/plans/review-libfoundation-v0.5.14-pr98-delta.md`)
**Approval:** operator, 2026-11-30: "Merge now, P3 the rest (Recommended)"
**Related:** `docs/bugs/2026-11-30-acg-login-two-step-review-fixes.md` (parent fix, landed `d5bf2b4`), `docs/bugs/2026-11-30-acg-login-two-step-identifier-first-form.md`
**Prior art:** both related docs above (same code, same day), read; `make find-similar-docs` not run (embeddings Keychain item locked over SSH)
**Affected:** lib-foundation `scripts/lib/acg/playwright/lib/pluralsight_login.js` `_submitForField` (`:84-96`), post-submit race (`:256-263`); `scripts/lib/acg/tests/providers/pluralsight_login.test.js`

## Findings (Argon; checked by Claude where noted)

1. **Untested fallback branch** (checked): an ancestor `<form>` with no matching submit control falls through to the
   page-wide filtered `SUBMIT_SELECTOR`. Jest's `makeLocator` always returns `count() = 1` for form and submit; the
   formless fixture has no `<form>` (`form.count() === 0`), so neither suite takes this branch.
2. **type="button" sign-in form after another form** (checked by reading the code): the form locator matches
   `button[type="submit"], input[type="submit"], button:not([type])` only, while `SUBMIT_SELECTOR` also has
   `button:has-text("Sign in")`. A login form whose button is `type="button"` finds no candidate, and the page-wide
   fallback presses the first match in DOM order, e.g. an earlier search form's submit. Possible fix: also match
   `button:has-text("Sign in")` (and "Continue") inside the form before falling back.
3. **MFA early exit never taken in jest** (not run; plausible): the mocked `waitForURL` rejects at once, so the race
   settles `url_timeout` before the MFA side; `postSubmit === 'mfa'` is never exercised, and the new test "MFA still
   refuses sign-in while the URL remains on /id" repeats "MFA signal present returns failure without solving".
   MFA refusal itself stays covered through the 3 s probe.
4. **Stale selector strings in tests** (checked): `pluralsight_login.test.js:171,334` still pass
   `'button[type="submit"], input[type="submit"]'` to `form.locator(...)`; they pass only because the mock ignores
   the selector.

Also still open, Argon's first-review nit: `_waitForEither` has no empty-array guard (unreachable today: always two
selectors).

## Fix direction (for triage, not a spec)

One small test-only change plus finding 2's selector arm, batched with other `pluralsight_login.js` P3s. Pair with the
P2 `docs/bugs/2026-11-30-acg-credentials-signin-clicks-acg-banner-not-form-submit.md` if that one reuses
`_submitForField`.
