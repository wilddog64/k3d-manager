# Bug: ACG two-step login (v0.5.14) — form submit needs an explicit type, every sign-in waits 3 s for MFA, untested branches

**Status:** LANDED — lib-foundation `release/v0.5.14` `d5bf2b4` (2026-11-30, Luna, verified by Claude); Argon delta re-review done (remaining items captured as P3)
**Priority:** P1 — rides with its parent `docs/bugs/2026-11-30-acg-login-two-step-identifier-first-form.md` (lib-foundation PR #98, blocks the v1.47.0 release PR)
**Introduced by:** lib-foundation `43ee50c` (release/v0.5.14)
**Should have been caught by:** review
**Introducing change reviewed:** yes (Argon, PR #98 diff review `v1470-libf-v0514-review-argon`; spec had Fable + Neon)
**Waiting on:** live check — since 2026-11-30 (Argon delta re-review: earlier F1/F2/F3/F5 Fixed, F4 nit still applies; 3 new test gaps + 1 hypothetical page shape captured as P3 `docs/bugs/2026-11-30-acg-login-submit-fallback-and-mfa-branch-test-gaps.md`; operator: "Merge now, P3 the rest")
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "Approved" (E1, E2; also: no extra Fable/Neon spec round, Argon re-reviews the fix diff)
**Severity:** medium — today's page works (both submits carry `type="submit"`, capture `~/.local/share/k3d-manager/acg-captures/2026-11-30-signin-m4/`); a small page change would hang 15 s and throw without a diagnostic
**Detected by:** Argon blind diff review of PR #98 (findings 1, 2, 3, 5) and Claude's verification mutants (form scoping untested)
**Prior art:** parent spec above (same code, same session); `make find-similar-docs` not run (embeddings Keychain item locked over SSH)
**Branch:** lib-foundation `release/v0.5.14` (PR #98, not merged)

## What is wrong (verified by Claude against `43ee50c`, 2026-11-30)

1. **Form submit requires `type="submit"`** (`pluralsight_login.js:84-93`, Argon F1). Inside a form only
   `button[type="submit"], input[type="submit"]` is tried, and the form branch returns unconditionally. A `<button>`
   with no `type` is a submit button in HTML; on such a page `_robustClick` waits 15 s and throws a Playwright timeout
   out of `loginWithPage` (no `ACG_LOGIN_DIAG`).
2. **Every successful sign-in waits 3 s for MFA** (`:252-259`, Argon F2). After the race, `anyVisible(page,
   MFA_SELECTORS, 3000)` now uses `waitFor`, so with no MFA field it always runs the full 3 s, even after `waitForURL`
   showed the browser left `/id`.
3. **The vanished-field branch is untested** (`:245-249`, Argon F3). Proven: with `if (!passwordFilled)` replaced by
   `if (false)`, jest 81/81 and the 6 login browser tests still pass.
4. **Form scoping is untested** (Claude mutant). With the form branch disabled, the filtered page-wide fallback picks
   the right button on every fixture, and E2 M1/M2 stay green.
5. **README marker row** (`README.md:61`, Argon F5) omits that `step=password` also appears with
   `reason=login_form_unavailable` (password-first page whose field vanished).

## Fix

- A. `_submitForField`: inside the form, candidates are `button[type="submit"], input[type="submit"], button:not([type])`,
  filtered with `hasNotText: /a cloud guru|\bsso\b/i`. If the form has no candidate (`count() === 0`), fall through
  to the existing filtered page-wide fallback instead of returning.
- B. The post-submit race returns which side won (`'navigated' | 'url_timeout' | 'mfa' | 'no_mfa'`). `mfa` →
  `mfa_required`. The 3 s MFA probe runs only when `urlLooksSignedOut(page.url())` is still true. Keep every
  timeout explicit.
- C. Jest: vanished field after `_waitForEither` (email visible then gone; password-first visible then gone) →
  `login_form_unavailable`, `ACG_LOGIN_DIAG` with `step=email` / `step=password`, screenshot allowed (nothing filled).
- D. Fixtures:
  - one-step: add an unrelated `<form id="search">` with `<button type="submit">Search</button>` **before** the sign-in
    form; its submit calls the binding with `'search'`.
  - two-step: a `fixtureMode = 'untyped-submit'` where screen 2's "Sign In" button has no `type` attribute.
- E. `README.md:61` row: add `step=password` with `login_form_unavailable`. `CHANGE.md` v0.5.14 entry: one line for A and B.

## Files

All in lib-foundation `release/v0.5.14`:
- `scripts/lib/acg/playwright/lib/pluralsight_login.js`
- `scripts/lib/acg/tests/providers/pluralsight_login.test.js` (`makeLocator` already has `.locator/.filter/.count`;
  add what C needs; the post-submit tests must count MFA `waitFor` calls)
- `scripts/lib/acg/tests/pluralsight-login.spec.js`
- `scripts/lib/acg/tests/fixtures/pluralsight-signin-one-step.html`, `scripts/lib/acg/tests/fixtures/pluralsight-signin-two-step.html`
- `README.md`, `CHANGE.md`

Fixture rules from the parent spec still hold (`page.route`, abort all else, scratch `XDG_STATE_HOME` asserted under
`os.tmpdir()`, Node-side binding records, `preventDefault`, `test.setTimeout(60000)`).

## Contract readers

Same as the parent spec (`acg_session_check.js:46,109`, `acg_pluralsight_login.js:31`, `sandbox.js:4`); no reason value,
marker or export changes. Verified by Argon (Q3) and Claude: callers branch on `ok`, `mfa_required`, `no_creds` only.

## Do not

- Touch `sandbox.js`, `MFA_SELECTORS`, `LOGGED_IN_SELECTORS`, `SIGNED_OUT_SELECTORS`, `acg_session_check.js`.
- Screenshot or print page text after a field was filled; print no credential value or length.
- Drop the 3 s MFA probe while the page is still on `/id` (MFA pages stay on the identity host).
- Use the network in tests; edit `scripts/lib/foundation/` in k3d-manager.

## Acceptance

```yaml
must:
  - id: M1
    text: "two-step fixture in untyped-submit mode: loginWithPage presses screen 2's untyped 'Sign In' and returns { ok: true, reason: 'authenticated' }"
  - id: M2
    text: "after a password submit that navigates off /id, loginWithPage makes no MFA waitFor call with the 3000 ms budget (jest counts calls)"
  - id: M3
    text: "an MFA field after the password submit, URL still on /id, still returns { ok: false, reason: 'mfa_required' } (jest and E2)"
  - id: M4
    text: "email (or password-first field) visible to _waitForEither, then gone before fill: reason=login_form_unavailable, one ACG_LOGIN_DIAG with step=email (or step=password)"
must_not:
  - id: N1
    text: "on the untyped-submit page loginWithPage throws or waits the 15 s submit timeout (pre-fix red: form branch finds no [type=submit])"
  - id: N2
    text: "on the one-step fixture with an earlier search form, the Node-side record shows a 'search' submit or no 'one-step' submit — regression guard for form scoping, green on pre-fix by design; named mutant: skip the form branch (always use the page-wide fallback)"
  - id: N3
    text: "the vanished-field branch is removable without a test failing; named mutant: replace if (!passwordFilled) at the login_form_unavailable branch with if (false) (pre-fix red: M4's tests do not exist)"
  - id: N4
    text: "a successful navigation off /id still waits 3 s for MFA (pre-fix red through M2's call count); named mutant: always run the 3000 ms MFA probe"
evidence:
  - id: E1
    proves: [M2, M3, M4, N3, N4]
    kind: offline
    intent: "lib-foundation's unit tests on fake pages show a sign-in that already left the login page goes straight on without a 3-second MFA wait, an MFA screen is still refused, and a login field that disappears is reported with where it stopped"
  - id: E2
    proves: [M1, M3, N1, N2]
    kind: offline
    intent: "headless Chrome on local copies of the sign-in page presses a 'Sign In' button that has no type, and on a page with a search box before the sign-in form it still submits the sign-in form, not the search"
interface:
  - "lib-foundation scripts/lib/acg: npm test and npm run test:e2e (not in CI); loginWithPage(page, username, password) unchanged; markers unchanged"
```

## Worker environment

As the parent spec: link `scripts/lib/acg/node_modules` to `/Users/cliang/src/gitrepo/personal/lib-foundation/scripts/lib/acg/node_modules`;
never `npm install`; the link shows as untracked (the `.gitignore` rule does not match a symlink): never stage it.

## Definition of done (worker)

1. In `scripts/lib/acg/`: `npm run check`, `npm test`, `npm run test:e2e` — command, exit code, every error line; say
   if the sandbox cannot launch Chromium.
2. For each `must_not` mutant: apply, show the test red, restore, show green.
3. Commit on the task branch only; list every choice the spec did not decide.

## Verification — 2026-11-30 (Claude, m4, outside the worker sandbox)

| Check | Result |
|---|---|
| Diff vs spec | matches Fix A-E and Files; no out-of-scope file |
| `npm run check` / jest / `test:e2e` | exit 0 / 85/85 / 14/14 (worker sandbox could not launch Chromium) |
| New tests on `43ee50c` code | 2 jest red; E2 untyped-submit red (16.6 s timeout throw), other 6 green (N2 green by design) |
| Mutant N2 skip form branch | killed: E2 one-step (search form submitted) + 2 jest |
| Mutant N3 vanished branch off | killed: 2 jest |
| Mutant N4 always 3 s MFA probe | killed: 1 jest |
| Land gate | `npm run check && jest && playwright test`, passed; pushed `43ee50c..d5bf2b4` |

