# Blind re-review brief — lib-foundation v0.5.14 PR #98, fix delta

**Status:** review brief, 2026-11-30
**Repo / branch:** `lib-foundation`, `release/v0.5.14`, read only
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "Approved" (review-fixes spec: no extra Fable/Neon spec round, Argon re-reviews the fix diff)
**Reviewer role:** blind, read-only; change no files. Re-review: you get only your own earlier findings.

## What to review

`git diff 43ee50c..HEAD` (one commit, `d5bf2b4`), then the whole of `scripts/lib/acg/playwright/lib/pluralsight_login.js`
as it now stands. Spec for the delta: `docs/bugs/2026-11-30-acg-login-two-step-review-fixes.md` is in k3d-manager, not
this repo; its intent: untyped form submit buttons count, a form without a submit control falls back to the filtered
page-wide selector, the 3 s MFA probe runs only while the URL is still on `/id`, and tests cover vanished fields, an
untyped submit, and a search form placed before the sign-in form.

## Files

| File | Change |
|---|---|
| everything in the diff, and `scripts/lib/acg/playwright/lib/pluralsight_login.js` | read only |

## Your earlier findings (mark each Fixed / Still applies, with file:line)

1. Form-scoped submit requires an explicit `type="submit"`; an untyped `<button>` hangs 15 s.
2. After the password submit, every sign-in waits the full 3 s MFA probe even after the URL left `/id`.
3. The vanished-field branch (`login_form_unavailable` after `_waitForEither` matched) has no test.
4. `_waitForEither` has no empty-array guard (nit).
5. README marker row omits `step=password` with `login_form_unavailable` (nit).

## Questions

1. Did the delta introduce a defect: a page where the A Cloud Guru or SSO button is pressed, a wrong form is
   submitted, an MFA screen is missed, a wait is unbounded, or a credential or screenshot leaks after a fill?
2. Can any new test pass without the delta? Is any behaviour in `pluralsight_login.js` still untested?

## Output

A verdict (APPROVE / NEEDS FIXES / REJECT), the five earlier findings marked, then numbered new findings with severity
(blocker / should / nit), file:line, problem, and a concrete fix. No praise.
