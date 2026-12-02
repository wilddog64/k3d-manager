# Bug: ACG auto-login cannot follow Pluralsight's two-step (email, then password) sign-in and clicks the wrong button

**Status:** LIVE-VERIFIED 2026-12-01 — E3 PASS on m5 (`ACG_SESSION_OK path=auto-login`, deploy/hub `7b65a382`, lib-foundation v0.5.14 tag `a094ce5`); subtree pull `7b65a382`
**Live evidence:** 2026-12-01 · run acg_get_credentials-m5-20261201T2005 · env m5-hub · scenario signed-out-automation-chrome · commit 7b65a382049ecfde3c401ad38ded9c759e027318 · proves E3
**Fix commit:** 7b65a382049ecfde3c401ad38ded9c759e027318 (k3d-manager subtree pull of lib-foundation v0.5.14; upstream fix `43ee50c`, merge `a094ce5`)
**Priority:** P1 — child of the P1 in `docs/bugs/2026-11-11-acg-auto-login-fails-without-recording-which-page-it-saw.md`; blocks the v1.47.0 release PR (operator, 2026-11-29)
**Introduced by:** pre-existing (Pluralsight changed its sign-in page by 2026-11-29; the code assumed one screen)
**Should have been caught by:** live check
**Introducing change reviewed:** no
**Severity:** high — unattended `make up CLUSTER_PROVIDER=k3s-aws`, `make e2e-sandbox-provision` and Slack `/cluster-up aws` cannot sign in
**Parent:** `docs/bugs/2026-11-11-acg-auto-login-fails-without-recording-which-page-it-saw.md` (captures: section "Capture — 2026-11-30")
**Prior art:** `docs/bugs/2026-11-11-acg-auto-login-fails-without-recording-which-page-it-saw.md` (slug glob) — parent, read; `docs/bugs/v1.14.0-bugfix-acg-pluralsight-autologin.md` — read, older single-screen form; `make find-similar-docs` not run (embeddings Keychain item locked over SSH, 2026-11-30)
**Branch:** lib-foundation `release/v0.5.14` cut from `main` (after v0.5.13, PR #97 merged); then subtree pull into k3d-manager `k3d-manager-v1.47.0`
**Approval:** operator, 2026-11-30: "1. I use sign in by my account 2. first email, next page password" (manual flow = email → Continue → password)
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "intents approved" (E1, E2, E3 of rev 3)
**Scope approval:** operator, 2026-11-30: "Allow out-of-scope (Recommended)" — `land --allow-out-of-scope` for the lib-foundation mirror doc only; it is in Files but shares this spec's repo-relative path, which `bin/k3dm-codex-dispatch:878` always refuses (spec defect: mirror filename)

## What the page does now (proven 2026-11-30)

Read-only captures on `m4-air.local`, Playwright 1.60.0, chromium-1223 = Chrome for Testing 148.0.7778.96 (the m5
automation browser's build). Screen 1 signed out with no input; screen 2 reached with the reserved placeholder
`probe-k3dm@example.com`, no real account. Files: `~/.local/share/k3d-manager/acg-captures/2026-11-30-signin-m4/`.

1. `goto https://app.pluralsight.com/id/signin` → HTTP 200, no redirect; the SPA then moves the main frame to
   `https://app.pluralsight.com/id`. At `domcontentloaded` the body is empty.
2. **Screen 1** (title `Sign-in - Pluralsight`, one `<form>`, no iframe, no shadow root), in DOM order:
   - `button` "Sign in using your A Cloud Guru credentials instead" (banner, **outside** the form, first in the DOM)
   - `form` → `input#email-address[name="email-address"][autocomplete="email"]` (**no `type` attribute**),
     `button[type="submit"]` "Continue"
   - `button` "Sign in with SSO" (outside the form)
3. **Screen 2** after Continue (URL back to `/id/signin`, same tab, no navigation to another host): the email shows as
   text with a "Change" control; `form` → `input#password[type="password"][name="password"][autocomplete="current-password"]`,
   `button[type="button"][aria-label="Show the password"]`, `button[type="submit"]` "Sign In". Banner and SSO buttons
   still present outside the form.
4. Operator's real account (2026-11-29, manual): email → Continue → password → signed in; no MFA screen.
5. Probe with the current module's selectors (`probe_submit.js`): screen 1 `EMAIL_SELECTOR` count **0**;
   `page.locator(SUBMIT_SELECTOR).first()` is **the banner** "Sign in using your A Cloud Guru credentials instead" on
   both screens (3 matches; CSS union returns DOM order). Screen 2 `PASSWORD_SELECTOR` count 1.
6. Probe `probe_robustclick.js`: `_robustClick` (dispatched DOM click) on the form's own `button[type="submit"]` on
   screen 1 advances to screen 2 (password visible). So the dispatched-click submit still works on the new page.

## Root cause

Two defects in lib-foundation `scripts/lib/acg/playwright/lib/pluralsight_login.js`:
1. `EMAIL_SELECTOR` (`:12`) has no arm for `email-address`/`autocomplete="email"`, and `loginWithPage` (`:195-204`)
   expects email and password on one screen, then submits once.
2. Submit is `page.locator(SUBMIT_SELECTOR).first()` (`:204`), page-wide, so the `button:has-text("Sign in")` arm
   picks the first "Sign in…" button in the DOM, which is now the ACG banner, not the form's submit.

## Fix (lib-foundation)

1. `EMAIL_SELECTOR` gains `input[name="email-address" i]`, `input[id="email-address" i]`, `input[autocomplete="email" i]`.
   Keep every existing arm and the ` i` flag on every name/id arm (existing tests `:319-343`).
2. Submit is scoped to the form that holds the field just filled: the field's nearest ancestor `form`, then its
   `button[type="submit"], input[type="submit"]`, first match. If the field has no ancestor form, fall back to
   `SUBMIT_SELECTOR` but skip any button whose text matches `/a cloud guru|\bsso\b/i` (covered by M5). Submit stays
   `_robustClick`.
3. `loginWithPage` flow. **Waiting rule:** every "is it there" check in the new flow uses
   `locator.waitFor({ state: 'visible', timeout })`, never `isVisible({ timeout })` — Playwright ignores that timeout
   (`node_modules/playwright-core/types/types.d.ts:14515`, "@deprecated This option is ignored"), so it returns at once.
   **Start:** the body is empty at `domcontentloaded`, so race `EMAIL_SELECTOR` and `PASSWORD_SELECTOR` visibility under
   one `FIELD_TIMEOUT_MS` budget (not two sequential waits); if the email field is visible, take the email step (a
   one-screen form never skips its email); if only the password is visible (a profile that remembers the email opens on
   screen 2), go straight to the password step; if neither, `login_form_unavailable` as today. After the email is filled:
   - if `PASSWORD_SELECTOR` becomes visible within 1500 ms (`waitFor`; single-screen form): fill it, submit once;
   - else submit the email form, then wait up to `FIELD_TIMEOUT_MS` for `PASSWORD_SELECTOR`; fill it; submit the
     password field's form.
   - If the password never appears after Continue: print `ACG_LOGIN_FIELDS_MISSING: email=filled password=missing`,
     a DIAG line with `reason=password_step_unavailable` and **no** screenshot (a field was filled), return
     `{ ok: false, reason: 'password_step_unavailable' }`.
   - After the password submit, race `page.waitForURL(u => !urlLooksSignedOut(u.toString()), { timeout: FIELD_TIMEOUT_MS })`
     against `waitFor` on the `MFA_SELECTORS`, before the MFA check and the `goto(SANDBOX_URL)`; a timeout of both falls
     through to today's checks (no throw). This replaces the fixed `domcontentloaded` + 2 s wait (`:205-206`), which returns at
     once on the SPA and could abort the sign-in request. A real password submit is not captured offline (no real
     account in probes); E3 proves it live.
   - MFA check, sandbox navigation and success/failure detection after that wait stay as today.
4. `ACG_LOGIN_DIAG` gains ` step=<email|password|submitted>` after `reason=`: `login_form_unavailable` → `email`,
   `password_step_unavailable` → `password`, `login_failed` → `submitted`. Every other field and its order is unchanged.
5. The two "already logged in" URL guards (`:191`, `:215`) use `!urlLooksSignedOut(page.url())` instead of
   `!page.url().includes('/id/signin')`, so the `/id` URL is treated as signed out without relying on
   `pageLooksLoggedIn`'s recheck.
6. Export the new constant(s) if tests need them; do not rename existing exports.

## Files

All in lib-foundation (`release/v0.5.14`):

- `scripts/lib/acg/playwright/lib/pluralsight_login.js`
- `scripts/lib/acg/tests/providers/pluralsight_login.test.js` (mocked-page unit tests). `makeLocator` (`:31-44`) has no `.locator()`, and locators are keyed by selector string; add a scoped-submit child locator and re-point these existing tests at it so none goes vacuous: `:115` area (`a field that never becomes visible`, assertion at `:123`), `:263-270` (`submit is dispatched, not clicked`), `:272-280` (`submit wait carries an explicit timeout`). Tests at `:200` and `:282` use `passwordVisible:false` and now reach the `password_step_unavailable` path: update their expected reason and keep their no-screenshot / no-credential assertions. The seven `makePage({ emailVisible: false ... })` calls at `:85, :116, :140, :150, :164, :227, :244` leave `passwordVisible` at its default `true` and would enter the password-only start (M6): add `passwordVisible: false` to each so they keep testing `login_form_unavailable`; `{ emailVisible: false, passwordVisible: true }` is reserved for M6. `makeLocator` gains `.locator()`, `.filter()`, `.count()`; `makePage` gains `waitForURL` (resolving or rejecting per test) so the post-submit wait cannot spin until Jest's timeout. Add assertions that `EMAIL_SELECTOR` contains each of its 7 arms (4 existing, including `input[type="email"]` and `input[id="username" i]`, plus 3 new). Banner/SSO proofs live only in the fixture spec.
- `scripts/lib/acg/tests/pluralsight-login.spec.js` (new; `@playwright/test`, run by `npm run test:e2e`; `tests/acg-restart.spec.js` is the precedent for fixtures, but this spec serves them through `page.route` because `loginWithPage` navigates to absolute Pluralsight URLs)
- `scripts/lib/acg/tests/fixtures/pluralsight-signin-two-step.html` (new; screen 1 → screen 2 built from the capture's structure: banner first and outside the form, `input#email-address` with no type, Continue, then `input#password`, Sign In)
- `scripts/lib/acg/tests/fixtures/pluralsight-signin-one-step.html` (new; banner first, then one form with `input[type="email"]`, `input[type="password"]`, submit — the regression control)
- `scripts/lib/acg/tests/fixtures/pluralsight-signin-formless.html` (new; banner and SSO buttons first, then email, password and a "Sign in" `button` with no `<form>` — covers the fallback, M5)
- `README.md` (marker table, `:61`: `ACG_LOGIN_FIELDS_MISSING`/`ACG_LOGIN_DIAG` — add `step=` and `password_step_unavailable`)
- `CHANGE.md` (new v0.5.14 entry; `:45` describes the v0.5.6 DIAG line)
- `docs/bugs/2026-11-30-acg-login-two-step-identifier-first-form.md` (short mirror pointing here)

Fixture rules:
- Serve `https://app.pluralsight.com/**` from the fixtures with `page.route`; abort every other request (no network).
- `beforeEach` points `process.env.XDG_STATE_HOME` at a fresh `mkdtemp` dir and asserts it starts with `os.tmpdir()`
  before any `loginWithPage` call; `afterEach` restores it and removes the dir (the `login_form_unavailable` path writes
  screenshots; without this, pre-fix runs write into the operator's real `~/.local/state/k3d-manager/acg-diag/`, the
  2026-11-14 test-leak bug again).
- **Record clicks and submits outside the document**, because `loginWithPage` navigates to `SANDBOX_URL` before it
  returns and a page variable would be lost (red-on-pre-fix depends on this): banner/SSO clicks and each form submit
  call a binding from `page.exposeBinding` (or fetch a beacon URL the route counts). The test reads the Node-side record.
- Every fixture form calls `preventDefault()` on submit (a dispatched click on a submit button triggers a native GET
  that would put field values in the URL).
- The two-step fixture calls `history.replaceState` to `/id` on load (as the real page does), then swaps screen 1 for
  screen 2 on Continue; the password submit sets the route state so `SANDBOX_URL` serves a page with
  `[data-testid="user-menu"]`; before that, `SANDBOX_URL` serves the screen-1 page. After a correct password submit
  the fixture navigates off `/id` after a short async delay (e.g. `location.assign('/library/')`), so the post-submit
  `waitForURL` resolves instead of stalling `FIELD_TIMEOUT_MS`.
- Each fixture test calls `test.setTimeout(60000)` (the config's 15 s equals `FIELD_TIMEOUT_MS`, so a pre-fix failure
  would be a timeout, not an assertion).
- `npm run test:e2e` is not in lib-foundation CI (`.github/copilot-instructions.md:83`): E2 runs by the worker and by
  Claude outside the sandbox before land, not in CI.

## Contract readers

Exports and markers of `pluralsight_login.js` (found with `git grep -n -E "EMAIL_SELECTOR|SUBMIT_SELECTOR|PASSWORD_SELECTOR|loginWithPage|SIGNIN_URL|ACG_LOGIN_DIAG|ACG_LOGIN_FIELDS_MISSING|login_form_unavailable"` in lib-foundation `main`, and `git grep` of the markers in k3d-manager outside the subtree):
- `pluralsight_login.js:12,14,195-204` — **writer**. Changes: new email arms, form-scoped submit, two-step flow, new reason `password_step_unavailable`, DIAG `step=`.
- `scripts/lib/acg/acg_session_check.js:46` — reads `loginWithPage` result; prints `reason=${loginResult.reason}` on `ACG_SESSION_EXPIRED` (`:109`). Gains one possible reason value; no parsing of the value. Unchanged code.
- `scripts/lib/acg/acg_session_check.js:114,123` — interactive fallback, `goto(SIGNIN_URL)` then waits for `!url.includes('/signin') && pageLooksLoggedIn`. The new page settles at `/id`; `pageLooksSignedOut` treats `/id` as signed out (`urlLooksSignedOut`, `:72`), so no false "logged in". Unchanged.
- `scripts/lib/acg/playwright/acg_pluralsight_login.js:31` — calls `loginWithPage`, branches on `ok`/`mfa_required`. Unchanged.
- `scripts/lib/acg/playwright/lib/sandbox.js:4` — imports `urlLooksSignedOut` only. Unchanged.
- `tests/providers/pluralsight_login.test.js`, `tests/providers/acg_session_check.test.js` — read exports and markers; the first is in Files.
- `README.md:61`, `CHANGE.md:45` — doc readers of the markers; in Files.
- k3d-manager: no reader of `ACG_LOGIN_DIAG`, `ACG_LOGIN_FIELDS_MISSING` or `login_form_unavailable` outside the subtree and docs (git grep, 2026-11-30).

## Do not

- Click, or locate submit through, the "A Cloud Guru credentials" banner or "Sign in with SSO".
- Screenshot or print page text after a field was filled; print no credential value or length (parent spec N1/N2 still hold).
- Touch `playwright/lib/sandbox.js` (its own banner trap at `:140` is a separate bug), the CDP browser lifecycle, `LOGGED_IN_SELECTORS`, `SIGNED_OUT_SELECTORS`, `MFA_SELECTORS` or `acg_session_check.js`.
- Use the network in tests; edit `scripts/lib/foundation/` in k3d-manager.

## Acceptance

```yaml
must:
  - id: M1
    text: "two-step fixture: loginWithPage fills input#email-address, submits screen 1 with the form's own submit, waits for the password, fills it, submits with the password form's own submit, and returns { ok: true, reason: 'authenticated' }"
  - id: M2
    text: "one-step fixture (email and password on one screen, banner first in the DOM): loginWithPage submits once with the form's submit and returns { ok: true, reason: 'authenticated' } (regression control)"
  - id: M3
    text: "two-step fixture where screen 2 never shows a password: result reason=password_step_unavailable, stderr has ACG_LOGIN_FIELDS_MISSING email=filled password=missing and one ACG_LOGIN_DIAG with reason=password_step_unavailable step=password and no screenshot="
  - id: M4
    text: "a one-time-code input after the password submit still returns { ok: false, reason: 'mfa_required' }"
  - id: M5
    text: "formless fixture (banner and SSO first, no <form>): loginWithPage submits with the 'Sign in' button, records no banner/SSO click, returns { ok: true, reason: 'authenticated' }"
  - id: M6
    text: "a page that opens on screen 2 (password visible, no email field): loginWithPage fills the password, submits the password form, returns { ok: true, reason: 'authenticated' }"
must_not:
  - id: N1
    text: "loginWithPage clicks the 'Sign in using your A Cloud Guru credentials instead' banner or 'Sign in with SSO' on any fixture, as recorded by the Node-side binding (pre-fix red on the one-step fixture: SUBMIT_SELECTOR.first() is the banner)"
  - id: N2
    text: "the two-step fixture ends in reason=login_form_unavailable or prints ACG_LOGIN_FIELDS_MISSING email=missing (pre-fix red: EMAIL_SELECTOR matches 0)"
  - id: N3
    text: "on the password_step_unavailable path stderr contains the username, the password, or screenshot=; the test first asserts the line 'ACG_LOGIN_DIAG: reason=password_step_unavailable step=password' exists (pre-fix red through that assertion: the path does not exist); named mutant: screenshotAllowed=true on that path"
  - id: N4
    text: "EMAIL_SELECTOR loses an existing arm or a name/id arm without the ' i' flag — regression guard, green on pre-fix by design (existing tests :319-343); named mutant: drop the input[name=\"email\" i] arm"
evidence:
  - id: E1
    proves: [M3, M4, N3, N4]
    kind: offline
    intent: "lib-foundation's unit tests drive the login code against fake pages: a missing password step is reported with where it stopped, no username, password or picture; an MFA screen is still refused; the email lookup keeps every old match"
  - id: E2
    proves: [M1, M2, M3, M5, M6, N1, N2]
    kind: offline
    intent: "a real headless Chrome signs in to local copies of the Pluralsight page (the new email-then-password page, the old one-screen page, a page without a form, and one that opens on the password screen), offline, and never presses the A Cloud Guru or SSO buttons"
  - id: E3
    proves: [M1]
    kind: live
    intent: "on the m5, with the Pluralsight session signed out in the automation Chrome, make e2e-sandbox-provision signs in by itself (ACG_SESSION_OK path=auto-login) with nobody at the screen"
interface:
  - "lib-foundation scripts/lib/acg: npm test (jest, mocked pages) and npm run test:e2e (@playwright/test, file fixtures served via page.route for https://app.pluralsight.com/**); loginWithPage(page, username, password); stderr markers ACG_LOGIN_FIELDS_MISSING, ACG_LOGIN_DIAG"
```

## Worker environment

- Repo: lib-foundation, branch `release/v0.5.14` (cut from `main` at `8737e56`, v0.5.13). No network in the sandbox.
- `scripts/lib/acg/node_modules/` is git-ignored and absent in a fresh worktree. Link the installed copy (jest 29,
  playwright 1.60, @playwright/test; chromium-1223 is in `~/Library/Caches/ms-playwright`):
  `ln -s /Users/cliang/src/gitrepo/personal/lib-foundation/scripts/lib/acg/node_modules scripts/lib/acg/node_modules`.
  Never run `npm install`; never commit the link (it is ignored by `.gitignore:2`).

## Definition of done (worker)

1. In `scripts/lib/acg/`: `npm run check`, `npm test`, `npm run test:e2e` (not in CI; must be run) — command, exit code, every error line. If the sandbox cannot launch Chromium, say so; Claude reruns E2 outside the sandbox.
2. For each `must_not`: break the guard, show its test red, restore, show green. List any that stayed green.
3. Do not commit (agy) / commit on the task branch only (codex), per the dispatch brief.
4. List every choice the spec did not decide.

## Review — 2026-11-30

- Fable (blind, Agent model fable): NEEDS FIXES — blocker: N1 recorded in a page variable lost at `goto(SANDBOX_URL)`
  (cannot fail); should-fix: N3/N4 pre-fix red claims, existing unit tests going vacuous, untested formless fallback,
  SPA post-submit timing, password-only start, README/CHANGE readers; nits (preventDefault, test timeout,
  replaceState, `page.route` vs `file://`, `:123`, E2 not in CI, E3 cannot prove N1, `step=` per reason). All applied
  in rev 2. Claims checked by Claude against `pluralsight_login.js:205-212`, `README.md:61`, `CHANGE.md:45`.
- Neon (`v1470-acglogin-review-neon`, agy gemini-4-neon-high, reviewed rev 2; not fully blind — its brief named
  Fable's verdict and this section was present): NEEDS FIXES — blockers: fixture spec lacks scratch `XDG_STATE_HOME`
  (real-HOME screenshot leak); seven `emailVisible:false` unit tests flip into the password-only path (Neon said six;
  Claude counted seven, `:150` included); `isVisible({ timeout })` ignores its timeout and the mocks lack `waitForURL`,
  fixtures never leave `/id`. Should-fix: race the startup waits; M3 also in E2; N4 asserts every arm. Nit: URL guards
  `:191/:215`; `sandbox.js:140` has the same page-wide "Sign in" trap (out of scope; separate bug capture offered).
  Claims checked by Claude (`types.d.ts:14515`, test call sites, `sandbox.js:140`). All applied in rev 3.

## Verification — 2026-11-30 (Claude, m4, outside the worker sandbox)

| Check | Result |
|---|---|
| Diff vs spec | matches Fix 1-6 and Files; helpers private; `isVisible` gone from `pluralsight_login.js`; mirror doc repointed from the ephemeral `.run/spec.md` to this spec by Claude before land |
| `npm run check` | exit 0 |
| `npm test` (E1) | 8 suites, 81/81 |
| `npm run test:e2e` (E2) | 13/13 (7 existing + 6 new); worker sandbox could not launch Chromium (MachPortRendezvous permission denied) |
| Scratch state dir | pre-fix screenshot written under `/tmp/acg-login-e2e-*`, not `~/.local/state` |
| Red on pre-fix (`8737e56` code + new tests) | E2 6/6 red: N2 two-step `login_form_unavailable email_matches=0`; N1 one-step `login_failed` (banner pressed, no submit). E1 6 red: N3, the two submit tests, 7-arm assert, and 2 render-race tests (new mock drops `isVisible`, so the old code throws: guards the `waitFor` rule) |
| Mutant N3 `screenshotAllowed=true` | killed: 2 jest + E2 M3 |
| Mutant N4 drop `input[name="email" i]` | killed: 2 jest |
| Extra mutant: drop the formless banner/SSO filter | killed: E2 M5 |
| Extra mutant: disable form scoping (always page-wide filtered fallback) | **survived** (E2 M1/M2 green): the filter alone finds the right button on every fixture, so no test needs form scoping. N1 still guarded. Gap: a fixture with an unrelated non-banner submit before the form would cover it |
| Land gate | `npm run check && jest && playwright test` via `land --test`, passed; pushed `8737e56..43ee50c` |


## E3 live evidence — 2026-12-01

m5, 2026-12-01 ~20:05 PST, operator: the 102-tab automation Chrome was killed (Pluralsight session gone with it); `./scripts/k3d-manager acg_get_credentials` on `deploy/hub` `7b65a382` (lib-foundation v0.5.14) printed `ACG_SESSION_OK path=auto-login`, then `Credentials written to ~/.aws/credentials` — signed in by itself, nobody at the screen. E3 run via `acg_get_credentials` rather than `make e2e-sandbox-provision`: with a sandbox already up, the terminal e2e path skips the session check and goes straight to the extend (`scripts/plugins/e2e.sh:570-577`); both call `_cdp_ensure_acg_session`.
