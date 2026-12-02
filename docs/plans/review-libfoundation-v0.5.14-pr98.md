# Blind diff review brief — lib-foundation v0.5.14 release PR #98

**Status:** review brief, 2026-11-30
**Repo / branch:** `lib-foundation`, `release/v0.5.14` vs `main`, read only
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "go ahead" (to opening the v0.5.14 release PR now with a blind Argon review in place of Copilot, which is capped until 2026-12-01)
**Reviewer role:** blind, read-only; change no files

## What to review

`git diff main...HEAD` in this worktree (one commit, `43ee50c`). Context: Pluralsight's sign-in page now shows the
email field first (`input#email-address`, no `type` attribute, a form with a "Continue" submit) and the password on a
second screen (`input#password`, "Sign In"). A "Sign in using your A Cloud Guru credentials instead" button and a
"Sign in with SSO" button sit outside the form and come first in the DOM.

1. `scripts/lib/acg/playwright/lib/pluralsight_login.js`: new `EMAIL_SELECTOR` arms; `_waitForEither`;
   `_submitForField` (form-scoped submit, filtered fallback with no form); two-step / one-screen / password-first flow
   in `loginWithPage`; `password_step_unavailable`; `ACG_LOGIN_DIAG` `step=`; `waitFor` replacing `isVisible`;
   post-submit wait.
2. `scripts/lib/acg/tests/providers/pluralsight_login.test.js` (jest, mocked page) and
   `scripts/lib/acg/tests/pluralsight-login.spec.js` with `tests/fixtures/pluralsight-signin-{two-step,one-step,formless}.html`
   (`@playwright/test`, served through `page.route`).
3. `README.md` marker table, `CHANGE.md` v0.5.14 entry, `docs/bugs/2026-11-30-acg-login-two-step-identifier-first-form.md`.

## Files

| File | Change |
|---|---|
| everything in the diff | read only |
| `scripts/lib/acg/acg_session_check.js`, `scripts/lib/acg/playwright/acg_pluralsight_login.js`, `scripts/lib/acg/playwright/lib/sandbox.js` | read only (callers and importers of `pluralsight_login.js`) |

## Questions

1. Correctness: any page shape where `loginWithPage` presses the A Cloud Guru or SSO button, submits the wrong form,
   or reports success without signing in? Consider the `_waitForEither` race (both selectors, timeouts, a resolve after
   the other already resolved), a `<form>` whose submit is not `button[type=submit]`/`input[type=submit]`, and the
   `Promise.race` after the password submit.
2. Secrets: can any path print or screenshot a filled credential, or the username or password, in `ACG_LOGIN_DIAG`,
   `ACG_LOGIN_FIELDS_MISSING` or an exception message?
3. Timing: is any wait unbounded, or longer than the callers can tolerate (`acg_session_check.js` and
   `acg_pluralsight_login.js`)? Does any reason value or marker change break a caller?
4. Tests: can any new test pass without the change in `pluralsight_login.js`? Does the browser suite touch the network
   or the real `~/.local/state`? Which behaviour in `pluralsight_login.js` has no test that would fail if it were removed?

## Output

A verdict (APPROVE / NEEDS FIXES / REJECT), then numbered findings with severity (blocker / should / nit), file:line,
problem, and a concrete fix. No praise.
