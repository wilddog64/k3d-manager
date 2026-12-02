# Bug: ACG unattended login fails with `ACG_LOGIN_FIELDS_MISSING` and records nothing about the page it saw

**Status:** LIVE-VERIFIED 2026-12-01 — unattended login works again on the two-step Pluralsight page: child fix `docs/bugs/2026-11-30-acg-login-two-step-identifier-first-form.md` E3 PASS (`ACG_SESSION_OK path=auto-login`, m5, deploy/hub `7b65a382`)
**Live evidence:** 2026-12-01 · run acg_get_credentials-m5-20261201T2005 · env m5-hub · scenario signed-out-automation-chrome · commit 7b65a382049ecfde3c401ad38ded9c759e027318 · proves E3
**Fix commit:** 7b65a382049ecfde3c401ad38ded9c759e027318 (k3d-manager subtree pull of lib-foundation v0.5.14, child fix docs/bugs/2026-11-30-acg-login-two-step-identifier-first-form.md)
**Priority:** P1 (operator, 2026-11-29: "go with P1") — unattended ACG login is broken for `make up` k3s-aws, `make e2e-sandbox-provision` and Slack `/cluster-up aws`; the manual sign-in workaround is hard on the new login method. Previously P2.
**Classified:** P2 by gemini-4-argon-medium, 2026-11-12 (Unattended ACG auto-login fails without diagnostic logging when the session expires, but operators can work around it by signing in manually on the host's CDP Chrome); Claude proposed P2. Agreed.
**Triage:** P1 → blocks the v1.47.0 release PR (operator, 2026-11-29). Earlier: carry → v1.44.0 (grooming 2026-11-12).
**Introduced by:** unknown
**Should have been caught by:** live check
**Severity:** medium — unattended cluster-up depends on a human at the M5's screen every few days; each recurrence of this flow is diagnosed by guessing
**Approval:** operator 2026-11-11: "can you investigate this and file bug if necessary"
**Intent approved:** operator, 2026-11-11
**Intent approval words:** "approve ACG auto-login P2"
**Prior art:** `scripts/lib/foundation/docs/bugs/2026-09-24-acg-pluralsight-login-click-preconditions.md`, `2026-09-12-acg-signin-wait-targets-dead-id-pluralsight-host.md`, `2026-09-12-acg-session-check-false-green-on-signed-out-page.md`, `2026-07-07-acg-session-check-render-race-false-negative.md` — read, same flow, different root causes, all FIXED; this is the fifth failure of the flow and the first filed for missing diagnostics (`make find-similar-docs` not run: vector store unreachable from the M4)
**Filed:** 2026-11-11
**Detected by:** Claude, reviewing operator Slack job `eebeb490` on the M5
**Affected:** lib-foundation `scripts/lib/acg/playwright/lib/pluralsight_login.js` (`loginWithPage`, `:108-143`), `scripts/lib/acg/acg_session_check.js` (`_main`, `:53-107`)
**Branch:** fix upstream in lib-foundation first (new release, then subtree pull into `k3d-manager-v1.47.0`); earlier spec branch `k3d-manager-v1.43.15`
**Release:** carried to v1.44.0 unless it lands in v1.43.15 — operator 2026-11-11: "sounds good" (to keeping P2 and carrying it). Workaround: sign in by hand on the M5's CDP Chrome; M5 job history shows one lapse in 9 days between uses (`7bd85dcc` 2026-11-01 OK, `eebeb490` 2026-11-10 expired), and auto-login has never succeeded on the M5

## Observed (M5, 2026-11-11, job output `~/.local/share/k3d-manager/webhook-jobs/eebeb490/output`)

    INFO: [acg] Reusing existing CDP browser on :9222
    INFO: Checking Pluralsight (ACG) session in Antigravity browser...
    ACG_CREDENTIALS: username=<present> password=<present>
    INFO: Session not authenticated — attempting headless Pluralsight login...
    ACG_LOGIN_FIELDS_MISSING: email=missing password=<…>
    INFO: headless auto-login did not succeed.
    ACG_SESSION_EXPIRED: Pluralsight session not authenticated and auto-login unavailable — sign in on the host CDP Chrome (http://127.0.0.1:9222) and re-run.

- `loginWithPage` went to `https://app.pluralsight.com/id/signin`, and no element matching `EMAIL_SELECTOR` became visible within 15 s.
- About 8 minutes later the CDP Chrome's only tab was `https://app.pluralsight.com/library/`, "Home | Pluralsight" (read-only `GET :9222/json/list`). Chrome had been running since 2026-11-08 08:17.
- The operator then signed in by hand. The rerun, job `c998511f` (02:27Z), printed `ACG_SESSION_OK path=existing-session`, so `LOGGED_IN_SELECTORS` do match a signed-in page.
- An anonymous GET of `/id/signin` from the M4 returns HTTP 200: a 3,021-byte Cloudflare-served page with no `<input>` and a `challenge-platform` reference. That fits a JavaScript shell or a bot check alike, and curl cannot tell them apart.

## Root cause

**Not established.** What the browser showed at the moment of failure is unknown, because nothing records it. Candidates:
1. A Cloudflare challenge on a cold navigation, which the CDP session cannot clear (memory `reference_acg_stale_tab_invalid_creds`, 2026-07-18).
2. A changed sign-in form whose email input matches none of the arms of `EMAIL_SELECTOR`.
3. A redirect to a signed-out page with no form.

The fix below is therefore diagnostics first. The next recurrence names its cause, and a follow-up fixes that cause.

## Fix (lib-foundation)

1. **Diagnostic line.** In `loginWithPage`, on the `login_form_unavailable` and `login_failed` paths, before returning, print one line to stderr:
   `ACG_LOGIN_DIAG: reason=<reason> url=<origin+path, query and fragment dropped> title=<page title, at most 80 chars, newlines removed> challenge=<yes|no> email_matches=<n> password_matches=<n> signed_out=<yes|no> logged_in=<yes|no>`.
   - `challenge=yes` when the title matches `/just a moment|attention required/i`, or an `iframe[src*="challenges.cloudflare.com"]` exists.
   - The counts are `page.locator(SELECTOR).count()`.
2. **Screenshot.** On `login_form_unavailable` only (no field has been filled), save `page.screenshot()` to `${XDG_STATE_HOME:-$HOME/.local/state}/k3d-manager/acg-diag/login-<UTC yyyymmddThhmmssZ>.png`:
   - create the directory with mode 0700 and the file with mode 0600;
   - keep the newest 5 files;
   - add `screenshot=<path>` to the diagnostic line.
   - A screenshot failure prints `screenshot=failed` and never changes the return value.
3. **Reason on the final message.** In `acg_session_check.js`, the `ACG_SESSION_EXPIRED:` line gains ` reason=<reason>`. The reason is the `loginWithPage` result reason (`login_form_unavailable`, `mfa_required`, `login_failed`, `no_creds`), or `no_attempt` when no credentials exist. `_autoLogin` returns the result object, not only `ok`. The thrown `Error('ACG_SESSION_EXPIRED')` message is unchanged.

## Files

All paths are in lib-foundation (`release/v0.5.6`).

- `scripts/lib/acg/playwright/lib/pluralsight_login.js`
- `scripts/lib/acg/acg_session_check.js`
- `scripts/lib/acg/tests/providers/pluralsight_login.test.js`
- `scripts/lib/acg/tests/providers/acg_session_check.test.js`
- `docs/bugs/2026-11-11-acg-auto-login-fails-without-recording-which-page-it-saw.md` (short mirror pointing here)

## Contract readers

The stderr markers `ACG_SESSION_EXPIRED`, `ACG_LOGIN_FIELDS_MISSING` and `ACG_LOGIN_MFA_REQUIRED`, plus the new `ACG_LOGIN_DIAG` (found with `git grep -n -E "ACG_SESSION_EXPIRED|ACG_LOGIN_"` outside docs):
- `acg_session_check.js:48,105-106` and `pluralsight_login.js:123` — **writers**. They change: a `reason=` field is appended, and a new DIAG line is added. The prefixes are unchanged.
- `scripts/lib/acg/playwright/acg_pluralsight_login.js:39` — **writer** of `ACG_LOGIN_MFA_REQUIRED`. Unchanged.
- `tests/providers/acg_session_check.test.js:66,79,118` and `tests/providers/pluralsight_login.test.js:108` — read with `toThrow('ACG_SESSION_EXPIRED')` / `stringContaining(...)`. Unchanged: prefix matches still hold.
- k3d-manager `scripts/plugins/e2e.sh:441` — mentions the session check in prose only; it does not parse the markers. Unchanged.
- k3d-manager webhook failure notes (`failure.md`) take their signature from the `make` exit, not these lines. Unchanged.
- New path `~/.local/state/k3d-manager/acg-diag/` — **writer**: this fix. No readers.

## Do not

- Print or screenshot anything after a field has been filled. Print no cookies, no page text other than the title, and no credential value or length.
- Change `EMAIL_SELECTOR`, `LOGGED_IN_SELECTORS`, the timeouts, or the login flow. The cause is unknown, so don't guess at it.
- Edit `scripts/lib/foundation/` in k3d-manager. Fix in lib-foundation on its own branch, not `feat/run-parallel`.

## Acceptance

```yaml
must:
  - id: M1
    text: "when no email field appears on the sign-in page, stderr has one ACG_LOGIN_DIAG line with reason=login_form_unavailable, url without query string, title, challenge, email_matches=0, and a screenshot path that exists with mode 0600"
  - id: M2
    text: "when the page title is 'Just a moment...' the DIAG line says challenge=yes (paired control: a plain sign-in page says challenge=no)"
  - id: M3
    text: "ACG_SESSION_EXPIRED line carries reason=<loginWithPage reason>, or reason=no_attempt when no credentials exist; the thrown error message stays 'ACG_SESSION_EXPIRED'"
  - id: M4
    text: "at most 5 screenshots are kept in the acg-diag directory"
must_not:
  - id: N1
    text: "the DIAG line or any screenshot is produced after a credential field was filled (login_failed path prints DIAG without screenshot=)"
  - id: N2
    text: "the DIAG line contains the username, the password, a cookie, or a URL query string (fixture URL carries ?token=SENTINEL and the username SENTINEL_USER; neither appears in stderr)"
  - id: N3
    text: "a screenshot error changes loginWithPage's return value or throws"
  - id: N4
    text: "a successful login (existing-session or auto-login) prints an ACG_LOGIN_DIAG line"
evidence:
  - id: E1
    proves: [M1, M2, M3, M4, N1, N2, N3, N4]
    kind: offline
    intent: "lib-foundation's own tests drive the login code against fake pages: when the sign-in form is missing it writes one line naming the page and saves a picture, flags a Cloudflare check, never shows a username, password or query string, and stays silent when login works"
  - id: E2
    proves: [M1, M3]
    kind: live
    intent: "the next time the Pluralsight session lapses on the M5, the Slack cluster-up output shows a DIAG line and a screenshot that tell us which page the browser saw, so the follow-up fix targets the real cause"
interface:
  - "lib-foundation: loginWithPage(page, username, password) and acg_session_check _main() with a stubbed Playwright page/browser, as in scripts/lib/acg/tests/providers/*.test.js; env XDG_STATE_HOME pointed at a scratch dir"
```

## Definition of done (worker)

1. Run `npm run check` and `npm test` in `scripts/lib/acg/`, with the command, exit code and every error line.
2. For each `must_not`: break the guard, show its test red, restore it, show it green. List any that stayed green.
3. "No read-only real-data run possible": a real run needs a signed-out Pluralsight session.
4. List every choice the spec did not decide.

## Verification — 2026-11-14 (Claude)

Landed in lib-foundation as `c7384ff` (Luna, gpt-6-luna; one correction round), pushed to `release/v0.5.6`.

Fable's review of run 1 found, and correction round 1 fixed:
- **HIGH (pre-existing):** when a sign-in field was visible but disabled or read-only, Playwright's `fill()` timeout error
  carried its call log, `- fill("<password>")`, and `acg_session_check.js` printed it (`INFO: auto-login error: …`), which
  reaches the Slack cluster-up output. Fable reproduced it with real Playwright 1.60.0. `fillIfVisible` now throws
  `fill_failed: <field>` with none of the original text.
- **MEDIUM:** one new test never pointed `XDG_STATE_HOME` at a scratch dir, so each jest run wrote fake screenshots into
  the operator's real `~/.local/state/k3d-manager/acg-diag` and ran retention there. Claude removed the 5 `fake-png`
  files. The tests now set a scratch dir in `beforeEach`, and a guard test asserts it.
- The title is now stripped of control characters, has the username replaced by `[redacted]`, and is printed quoted.
  `ACG_SESSION_EXPIRED` reports `login_error` for a throw and `post_login_probe_failed` when login succeeded but the
  follow-up check did not. The screenshot path is kept when retention fails; a symlinked `acg-diag` is refused; a relative
  `XDG_STATE_HOME` is ignored.

Evidence:
- **E1:** `npx jest` in `scripts/lib/acg`, outside the sandbox with a scratch `HOME`: 8 suites, 66/66. `npm run check` and
  `git diff --check` rc 0.
- **Pre-fix:** run 1's new tests on `23a5753` failed 7 of 8. N4 passed there as expected, because pre-fix never prints a
  DIAG line.
- **Mutants:** each turned a test red. Claude: fill error rethrown raw; scratch `XDG_STATE_HOME` removed (the screenshots
  then landed in the scratch `HOME`); username redaction off. Luna: retention sorted ascending; directory mode 0755; the
  Cloudflare iframe check dropped; title truncation dropped; control-character strip dropped; screenshot allowed after
  the email field was filled.
- The real `~/.local/state/k3d-manager/acg-diag` did not exist before or after any run.
- **Land:** the lib-foundation mirror doc shares this spec's path, which land always treats as out of scope, so it landed
  with `--allow-out-of-scope`. It was the only out-of-scope file.
- **Independent verifier (Opus, Fix and Acceptance sections only, own node harness, no jest tests read):** 8/8 PASS on
  `c7384ff`. N1–N4 cannot fail on pre-fix `23a5753`, because pre-fix has no DIAG or screenshot code. Instead each has a
  positive control, a mutant the check caught: a screenshot on `login_failed` (N1), a raw URL plus an unredacted title
  (N2). N3's control is the throwing screenshot call, which was seen to run. M3: pre-fix prints no `reason=`. M4: after 8
  runs exactly the newest 5 screenshots by mtime remain, and an unrelated file is kept. With a symlinked `acg-diag` the
  line says `screenshot=failed` and nothing is written through the link. Real `acg-diag` absent before and after; both
  repo trees clean.
- **E2 (live): pending.** It needs the lib-foundation v0.5.6 release, the subtree pull here, and the next lapsed
  Pluralsight session on the M5.


## Recurrence — 2026-11-29 (m5, `make e2e-sandbox-provision`, run `1796010286-26748`)

Operator ran `make e2e-sandbox-provision` on the hub (login Keychain unlocked in that SSH session). Step 1/12 of
`make up CLUSTER_PROVIDER=k3s-aws`, ~19:55 PST, captured by Claude from tmux (secrets filtered):

    ACG_CREDENTIALS: username=present [password present]
    INFO: Session not authenticated — attempting headless Pluralsight login...
    ACG_LOGIN_FIELDS_MISSING: email=missing ...
    ACG_LOGIN_DIAG: reason=login_form_unavailable url=https://app.pluralsight.com/id title="Sign-in - Pluralsight" challenge=no email_matches=0 password_matches=0 signed_out=yes logged_in=no screenshot=failed
    ERROR: Pluralsight login timeout
    ERROR: [e2e] sandbox provisioning: make up CLUSTER_PROVIDER=k3s-aws failed; see its output above

What this shows:
- The diagnostic fix (`c7384ff`, lib-foundation v0.5.6) works as far as the `ACG_LOGIN_DIAG` line: page, URL, title and
  no challenge are recorded. Its screenshot did not (`screenshot=failed`).
- The login itself still fails: on the real sign-in page, neither the email nor the password selector matches
  (`email_matches=0 password_matches=0`) and there is no challenge, which points to a changed Pluralsight sign-in form
  (or a form rendered where the lookup does not see it, e.g. an iframe or delayed render), not to a lapsed credential.
- The e2e run stopped at that step with exit 1 and named it (v1.47.0 P1 behaviour, P1-EL1 failure path).

Workaround unchanged: sign in by hand on the m5's CDP Chrome (:9222), then rerun. Next step for triage: a selector fix
in lib-foundation from a capture of the current sign-in DOM (and fix the screenshot so the next recurrence carries it).

**Operator confirmation, 2026-11-29 ~20:00 PST:** "it is hard to login to acg. they change login method" — Pluralsight
changed its sign-in method, so the email/password selectors find nothing (cause confirmed; not a lapsed credential).
Manual sign-in is also harder than before, which weakens the documented workaround. Also seen: the CDP browser on
m5 :9222 is Playwright "Google Chrome for Testing" (chromium-1223, profile `pw-profile`, pid 44504) running for 28 days
with ~10 leaked `about:blank` tabs; the login code reuses it at any age. A restart is hygiene, not the fix.

Consequence: unattended ACG login, so `make up CLUSTER_PROVIDER=k3s-aws`, `make e2e-sandbox-provision` and Slack
`/cluster-up aws`, cannot complete until the login flow is rewritten for the new method. The v1.47.0 P1-EL1 healthy
path is blocked on this. Proposed for re-triage: P1 (Claude), since the workaround now barely works; the operator decides.

**Operator probe on m5, 2026-11-29 ~20:10 PST (`make creds`):** Safari reaches the right sign-in URL; the automation's
Chrome "failed" to get there; when the operator copied the URL into Chrome by hand, the ACG sign-in **succeeded**. So the
browser is not refused by Pluralsight; the automation's navigation to the new sign-in page is what breaks (wrong URL,
an unfollowed redirect, or a field lookup before the new page renders). Confirmed (operator): the manual sign-in used the
same Chrome for Testing instance `make creds` launched, so Pluralsight serves that browser normally; the fix is in the
login script's navigation and field lookup, not a browser swap. Still to capture: the URL the automation opened vs the one
pasted, and each screen of the new sign-in flow.

**Rest of the flow still works (m5, 20:10 PST):** after the manual URL paste, `make creds` reported `ACG_SESSION_OK path=existing-session`, read the cloud-sandboxes page and rewrote `~/.aws/credentials` at 20:10:42 (Claude, mtime check only, no value read). So only the unattended sign-in navigation is broken; the sandbox and credential steps work on the new site. Workaround for tonight: sign in once by hand in the automation Chrome, then run `make e2e-sandbox-provision`.

## Capture — 2026-11-30 (m4, Claude, read-only)

Fresh signed-out headless Chromium (Playwright 1.60.0, chromium-1223 = Chrome for Testing 148.0.7778.96, the same build
as the m5 CDP browser), host `m4-air.local`, 2026-11-30 12:18Z. No credentials entered, nothing submitted. Script and
output (JSON per stage, screenshots): `~/.local/share/k3d-manager/acg-captures/2026-11-30-signin-m4/`.

- `goto https://app.pluralsight.com/id/signin` returns HTTP 200 with no HTTP redirect; about 1 s later the page's own
  JavaScript moves the main frame to `https://app.pluralsight.com/id` (client-side navigation). At `domcontentloaded`
  the body is empty and has no form, so any lookup at that moment finds nothing.
- After render (networkidle and +10 s, the same result), title `Sign-in - Pluralsight`, one form, no iframe or shadow
  root holding the fields. This is an **identifier-first** form: **email only**, no password field on this screen:
  - `input#email-address[name="email-address"][autocomplete="email"]` with **no `type` attribute** (so `type=text`)
  - `button[type="submit"]` "Continue"
  - `button` "Sign in using your A Cloud Guru credentials instead" (separate path, banner above the form)
  - `button` "Sign in with SSO"

**Root cause (screen 1, proven):** `EMAIL_SELECTOR` (`pluralsight_login.js:12`) is
`input[type="email"], input[name="username" i], input[name="email" i], input[id="username" i]`. The new input has no
`type`, and `name`/`id` are `email-address`, so every arm misses (`email_matches=0`, as `ACG_LOGIN_DIAG` reported on
m5). `PASSWORD_SELECTOR` cannot match because the password is no longer on the first screen
(`password_matches=0`). `loginWithPage` (`:195-204`) fills email and password together and then clicks submit, so it
cannot follow a two-step flow even with a fixed email selector.

**Still unknown (needs the operator, real account):** what screen 2 is after "Continue" (password on `/id`, a redirect
to another host, an emailed code or magic link, or MFA), and whether the operator's manual sign-in on 2026-11-29 went
through "Continue" or through "Sign in using your A Cloud Guru credentials instead". Claude does not submit the real
account's email from a probe. The fix spec waits on that answer.

**Screen 2 and fix spec, 2026-11-30:** operator confirmed the manual flow is email → Continue → password on their own account (not the A Cloud Guru banner). Screen 2 captured with a reserved `example.com` placeholder; a second defect found: the page-wide `SUBMIT_SELECTOR.first()` resolves to the A Cloud Guru banner button. Fix spec: `docs/bugs/2026-11-30-acg-login-two-step-identifier-first-form.md`.

## Live verification — 2026-12-01

m5, 2026-12-01 ~20:05 PST, operator: the 102-tab automation Chrome was killed (Pluralsight session gone with it); `./scripts/k3d-manager acg_get_credentials` on `deploy/hub` `7b65a382` (lib-foundation v0.5.14) printed `ACG_SESSION_OK path=auto-login`, then `Credentials written to ~/.aws/credentials` — signed in by itself, nobody at the screen.
