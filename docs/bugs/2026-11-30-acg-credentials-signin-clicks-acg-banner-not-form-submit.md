# Bug: `make creds` sign-in (`handleSignIn`) submits through a page-wide "Sign in" button, now the A Cloud Guru banner

**Status:** OPEN — captured 2026-11-30, not triaged
**Priority:** P2 (Neon 2026-12-05; was: P2 (proposed by Claude) — the credentials path cannot finish an unattended sign-in on Pluralsight's new two-step page; w)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Unattended credential extraction clicks the wrong button, but manual sign-in remains a workaround."
**Triage:** lib-foundation next release, ACG Playwright batch (needs sandbox live check) — operator, 2026-12-05 ("approved"; Neon classification docs/reviews/2026-12-05-v149-bug-triage-neon-classification.md)
**Branch:** lib-foundation next release branch
**Introduced by:** pre-existing (Pluralsight's sign-in page change by 2026-11-29 made the page-wide selector hit the banner)
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Waiting on:** dispatch — since 2026-12-05
**Severity:** medium
**Filed:** 2026-11-30
**Detected by:** Neon spec review (`v1470-acglogin-review-neon`, nit 6) of the ACG login P1 fix; confirmed by Claude in code
**Approval:** operator, 2026-11-30: "1. yes, please" (to "capture a separate bug for the same trap in `sandbox.js:140`")
**Related:** `docs/bugs/2026-11-30-acg-login-two-step-identifier-first-form.md` (P1 fix for `pluralsight_login.js`, which explicitly leaves `sandbox.js` alone) and its parent `docs/bugs/2026-11-11-acg-auto-login-fails-without-recording-which-page-it-saw.md`
**Prior art:** slug glob `docs/bugs/*sandbox*sign*`, `*banner*` — none; related P1 above, read, different code path; `make find-similar-docs` not run (embeddings Keychain item locked over SSH)
**Affected:** lib-foundation `scripts/lib/acg/playwright/lib/sandbox.js` `handleSignIn` (`:104-150`), called by `scripts/lib/acg/playwright/acg_credentials.js:43` (the `make creds` / credential-extraction path)

## What is wrong (from code at lib-foundation `main` `8737e56`, and the 2026-11-30 page capture)

- Password submit (`sandbox.js:140`): `page.locator('button[type="submit"], button:has-text("Sign in"), button:has-text("Log in")').first()`.
  On the new page the first matching button in DOM order is "Sign in using your A Cloud Guru credentials instead"
  (outside the form); proven for the same union in `pluralsight_login.js` by `probe_submit.js`
  (`~/.local/share/k3d-manager/acg-captures/2026-11-30-signin-m4/`). So the script would click the banner, not "Sign In".
- The visibility checks (`:106`, `:131`, `:137`, `:141`) use `isVisible({ timeout })`; Playwright ignores that timeout
  (`playwright-core/types/types.d.ts:14515`), so each check returns at once.
- Possibly related, unproven: on 2026-11-29 the operator's `make creds` probe reported the automation Chrome "failed" to
  reach the sign-in page until the URL was pasted by hand.

## Fix direction (for triage, not a spec)

Reuse the form-scoped submit and `waitFor` rules from the P1 fix (or call `loginWithPage`), with fixture tests like
that spec's E2.
