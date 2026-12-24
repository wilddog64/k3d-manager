# v0.0.21 child R: one login for the demo site

**Status:** LANDED — tw-stock-demo@d754ff22 (auto: land 2026-12-21; verify pending); rev 2, 2026-12-21 (Claude): Neon READY WITH FIXES, all findings taken over, the main ones tested on local copies; intents approved, with Luna
**Intent approved:** operator, 2026-12-21
**Intent approval words:** "Approve both (Recommended)" (card with OL-E1 and OL-E2 in STE wording, read from this spec)
**Operator:** "that's different from desktop browser and it is confusing. if my friend did the same he will not know what happen" (2026-12-21); card answer: "Remove the second login"
**Security note:** a decision of the operator (2026-12-21). After it, the friend's mailbox alone opens the site; the Grafana password is no second layer any more. Accounts that come in this way are Viewer. It settles the question "decide whether the second login stays" in `docs/plans/tw-stock-demo-security-demo-site-sessions.md`.
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude

## Why

A visitor enters the Cloudflare email code and then meets a Grafana login page with no explanation. A browser with a valid Grafana session does not show it, so the operator's Mac and a new phone behave differently.

## Facts (Claude, m4, 2026-12-21; the pinned image `grafana/grafana:12.4.15@sha256:2894082f...`, own test keys, RS256)

Settings `GF_AUTH_JWT_ENABLED`, `_HEADER_NAME=Cf-Access-Jwt-Assertion`, `_EMAIL_CLAIM=email`, `_USERNAME_CLAIM=email`, `_EXPECT_CLAIMS={"iss":...,"aud":[...]}`, `_AUTO_SIGN_UP=false`, `_SKIP_ORG_ROLE_SYNC=true`, `GF_USERS_ALLOW_SIGN_UP=false`:

| # | Request | Answer |
|---|---|---|
| F1 | good token, email of an existing Viewer account | `/` 200, role Viewer, not admin; `/login` goes to `/` |
| F2 | the same with `role: Admin` in the token | Viewer |
| F3 | good token, email without an account | 401 `Sign up is disabled`; `/` goes to the password page |
| F4 | wrong key, `alg: none`, wrong `aud`, wrong `iss`, expired, no `email` | 401 each |
| F5 | only the header `Cf-Access-Authenticated-User-Email` | 401 |
| F6 | F3 plus a valid admin session cookie | admin, as today |
| F7 | F1 plus an old admin session cookie | the Viewer account wins |
| F8 | key address not reachable | token refused, password login works |
| F9 | two emails with the same `sub` | the same Grafana account, its email changes. Cloudflare signs `sub`; one user has one |

- F10: Cloudflare adds `Cf-Access-Jwt-Assertion` to each request of a hostname behind Access. Keys: `https://<team>.cloudflareaccess.com/cdn-cgi/access/certs`; they rotate, so a fixed key file would stop working. `iss` is `https://<team>.cloudflareaccess.com`, `aud` holds the application's AUD tag.
- F11: no NetworkPolicy selects the Grafana pod (`deploy/demo-host/platform/*.yaml`: only `demo-edge` and `kgi-collector`), so it can reach the key address.
- F12: the team name, hostname and AUD tag must not be in the repo (`deploy/demo-host/README.md`, child G).
- F14: without the Secret (three values unset, the fixed ones set) Grafana starts, the password login works, a token is refused.
- F15: key address missing while enabled: Grafana ends at start ("key set for jwt verification is not configured"). `expect-claims` missing: a token of ANOTHER application of the same Cloudflare team is accepted. So the three values are written together, and `check` refuses a partial Secret.
- F16: a token login sets no `grafana_session` cookie; the next request without a token gets 401.
- F17: `deployment/grafana` uses `Recreate`: a failed restart leaves Grafana down.
- F18: `deploy.sh deploy` and `rollback` do not prune, so the Secret stays; a rollback to before child R ignores it.
- F13: over the tailnet there is no Cloudflare header: password login, as today.

## Change

1. **`deploy/demo-host/app/grafana.yaml`**, new env:
   - from Secret `grafana-access-login`, each `optional: true`: `GF_AUTH_JWT_ENABLED` (key `enabled`), `GF_AUTH_JWT_JWK_SET_URL` (`jwk-set-url`), `GF_AUTH_JWT_EXPECT_CLAIMS` (`expect-claims`);
   - fixed: `GF_AUTH_JWT_HEADER_NAME` `Cf-Access-Jwt-Assertion`, `GF_AUTH_JWT_EMAIL_CLAIM` `email`, `GF_AUTH_JWT_USERNAME_CLAIM` `email`, `GF_AUTH_JWT_AUTO_SIGN_UP` `"false"`, `GF_AUTH_JWT_SKIP_ORG_ROLE_SYNC` `"true"`, `GF_AUTH_JWT_ALLOW_ASSIGN_GRAFANA_ADMIN` `"false"`, `GF_AUTH_JWT_URL_LOGIN` `"false"`;
   - `GF_USERS_ALLOW_SIGN_UP` and `GF_AUTH_ANONYMOUS_ENABLED` stay `"false"`.
2. **The same file, login page:** `GF_USERS_LOGIN_HINT` `Grafana 帳號（不是 email 驗證碼）`, `GF_USERS_PASSWORD_HINT` `Grafana 密碼`, for a visitor who still meets the page (F3, F8, F13).
3. **`deploy/demo-host/bootstrap.sh access-login [--off]`** (sudo). No argument: set. `--off`: turn off. Anything else: `fail`. The dispatcher passes the arguments on (`shift; access_login "$@"`).
   - **Set** needs a terminal. Two hidden prompts (`read -rs`): `Cloudflare team name: ` (`^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$`) and `Access application AUD tag: ` (`^[0-9a-f]{64}$`). Anything else: `fail`, nothing written. Clear both variables before every way out.
   - `deployment/grafana` must exist, else `fail 'run the deploy first'`.
   - Fetch `https://${team}.cloudflareaccess.com/cdn-cgi/access/certs` with `curl -fs --max-time 10 --proto '=https' --max-redirs 0`, stderr to `/dev/null` (`-S` prints the host name), the address through `--config -` on stdin, not as an argument. No answer or no non-empty `keys` list: `fail 'Cloudflare gives no keys for this team name'`, nothing written.
   - One write of the whole Secret through stdin, as `kgi_login` does (no `last-applied` copy): `enabled` `true`; `jwk-set-url` the address above; `expect-claims` `{"iss":"https://${team}.cloudflareaccess.com","aud":["<AUD>"]}` (a list, no `/` at the end of `iss`); annotation `demo-host/updated-at` with the UTC time (`date -u +%Y-%m-%dT%H:%M:%SZ`).
   - Then `rollout restart` and `rollout status --timeout=120s`, each guarded: on failure `fail` with `Grafana did not start; run: sudo bash deploy/demo-host/bootstrap.sh access-login --off` (F17; without the guard `set -e` ends the script without the hint).
   - **Off** needs no terminal: delete the Secret (missing is fine), restart, wait, guarded in the same way.
   - No team name or AUD tag on stdout, stderr, in arguments or in the environment of a child process.
   - Worker notes: `test_demo_host.py:1032` refuses dotted lowercase names in `deploy/demo-host/`: write `${team}.` with braces, and in inline Python use `from json import load`. `test_demo_host_edge.py:101` refuses `cloudflareaccess.com`, email addresses and 40 or more unbroken characters in the README.
4. **`bootstrap.sh check`:** Secret `NotFound`: `SKIP: access login (not set)`. Any other read error: `FAIL: access login`. `PASS: access login set` only when all of this is true, else `FAIL: access login`: the three keys are there and not empty, `enabled` is `true`; the annotation is there; there is exactly one pod `app=grafana`, `Running` and `Ready`, created at or after the annotation's time; its container takes `GF_AUTH_JWT_ENABLED` from the Secret (F18).
5. **`deploy/demo-host/README.md`** (`:40` and the public-link part) and **`docs/friend-session-runbook.md`** (`:28`-`:30`, `:40`-`:54`, `:74`, `:99`, `:111`, `:116`): change the present text, do not add a second version. Keep README `:37` and "Access application" before "route" (`test_demo_host_https.py:17`, `test_demo_host_edge.py:103`). Contents:
   - The friend's account is a Viewer with **exactly the email that Access allows**, with a random password that nobody gets. An account that exists already gets a new random password, and its sessions are ended.
   - What the friend sees: email, code, chart. "Sign out" in Grafana signs in again at once while the Cloudflare login is valid.
   - Never give an account with an Access email the role Admin or Editor. The `admin` account keeps the email `admin@localhost`.
   - After the operator has a Viewer account with an Access email, the admin login works **only over the tailnet**; through the Cloudflare link they are the Viewer (F7).
   - Remove someone at once: disable the account in Grafana, take the email out of the Access policy, and use "Revoke existing tokens" in Cloudflare. Taking the email out alone leaves a login that was given before valid until it ends (Cloudflare's default is 24 hours).
   - A failed restart leaves Grafana down until `access-login --off`.

## Files

| File | Change |
|---|---|
| `deploy/demo-host/app/grafana.yaml` | 1, 2 |
| `deploy/demo-host/bootstrap.sh` | 3, 4 |
| `deploy/demo-host/README.md` | 5 |
| `docs/friend-session-runbook.md` | 5 |
| `tests/test_demo_host.py` | T1; stub at `:950` |
| `tests/test_demo_host_edge.py` | T2 to T5, beside the `tunnel-token` tests (`:57`); stub at `:117` |
| `tests/test_demo_host_apparmor.py` | only the `kubectl` stub at `:131` |
| `tests/test_demo_host_https.py` | only the `kubectl` stub at `:96` |

In these four files the `kubectl` stub answers `Error from server (NotFound)`, exit 1, for `get secret grafana-access-login`; today it answers exit 0 with nothing, and `check` would say FAIL.

## New tests

- **T1** manifest: every name and value of change 1 and 2 exactly, the three Secret keys `optional: true`. Identifiers: in `grafana.yaml`, the README and the runbook, after `sha256:<64 hex>` is taken out, no `cloudflareaccess.com` and no 64-hex text; in `bootstrap.sh` only `${team}.cloudflareaccess.com`, and no 64-hex text except `K3S_SHA256`, `K3S_INSTALL_SHA256` and `sha256:` digests.
- **T2** `access-login` with stubs for `kubectl` and `curl` and a pseudo-terminal: one Secret write with exactly the three values and the annotation; then restart and wait. Neither value on stdout or stderr, in the arguments or in the environment of any stub. `curl` has no `-L`, `-k`, `-S`.
- **T3** exit 1, no Secret write, neither value printed: team `a.b`, `-a`, `a"b`, empty; AUD with 63 hex, with capital letters; no terminal; no root; no deployment; `keys` empty, not JSON; `curl` fails and writes the host name to stderr; an unknown argument; two arguments.
- **T4** `--off` without a terminal: delete and restart; missing Secret is fine. A failed restart (set and off) prints the hint.
- **T5** `check`, output and exit code: SKIP; PASS; FAIL for a read error, each key missing or empty, `enabled` `false`, no annotation, pod older than the annotation, pod not ready, two pods, pod without the Secret reference.

## What NOT to do

- No automatic accounts, no role from the token, no anonymous access. Do not change `cloudflared`, Access, the tailnet or the admin login.
- No real team name, hostname, email or AUD tag in code, tests or documents. Do not contact Cloudflare in a test.

## Mutants (Claude, one at a time)

`expect-claims` without `aud` (T2); auto sign-up on (T1); role sync on (T1); one key not optional (T1); `curl -S` (T3); no guard at the restart (T4); `check` without the pod's age, and with an empty key accepted (T5).

## Contract readers

| Contract | Readers and writers | After |
|---|---|---|
| Secret `stock-demo/grafana-access-login` | writer `bootstrap.sh access-login`; readers `grafana.yaml`, `bootstrap.sh check` | new, optional |
| `bootstrap.sh` commands (usage line, `:626`) | operator; `deploy/demo-host/install-remote.sh` calls other commands only | one more command |

## Acceptance

```yaml
must:
  - id: OL-1
    text: A visitor who is on the Access list and has an account sees the live chart directly after the Cloudflare code.
must_not:
  - id: OL-N1
    text: Someone without a valid Cloudflare login or without an account gets in, or a visitor gets more than Viewer.   # T1, T2, T5; F1 to F5 and F15 repeated on the final settings
  - id: OL-N2
    text: The operator cannot log in as admin any more, or a missing Secret stops Grafana.   # F6, F8, F13, F14, T1
  - id: OL-N3
    text: The team name or the AUD tag gets into the repo or the output.   # T1, T2, T3
evidence:
  - id: OL-E1
    proves: [OL-1, OL-N1, OL-N2, OL-N3]
    kind: offline
    intent: "Claude shows on a local copy of the same Grafana, with test keys, that a good Cloudflare login opens the chart as Viewer, that forged, expired and unknown logins are refused, and that the admin password still works."
    command: pytest tests/test_demo_host.py tests/test_demo_host_edge.py; F1 to F9 and F14 to F16 with the settings from the final manifest and the keys from an address
  - id: OL-E2
    proves: [OL-1, OL-N2]
    kind: live
    intent: "After the demo server update, you run the new command once and make a Viewer account with your own Access email. Then your phone shows the chart directly after the Cloudflare code, with no Grafana login page. Your admin login still works over the tailnet."
    command: operator, phone and Mac
interface:
  - "sudo bash deploy/demo-host/bootstrap.sh access-login [--off]"
```
