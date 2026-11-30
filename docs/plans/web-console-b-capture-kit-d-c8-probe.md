# Web Console B capture kit — child d: c8 sends real no-JWT requests (no-login probe, uncovered second hostname)

**Status:** LANDED — bca42756 (auto: land 2026-11-30; verify pending); Luna `v1470-wcb-c8probe`; Fable and Neon reviews adjudicated (see `## Review log`)
**Parent:** [`web-console-b-capture-kit.md`](web-console-b-capture-kit.md) §8 (enabling work of v1.47.0 plan 5, [`v1.45.0-web-console-b-captures.md`](v1.45.0-web-console-b-captures.md) C8; no release slot)
**Bug:** [`docs/bugs/2026-11-28-wcb-capture-c8-cannot-send-a-request-without-a-jwt.md`](../bugs/2026-11-28-wcb-capture-c8-cannot-send-a-request-without-a-jwt.md) (P2; Argon classified P1)
**Branch:** task branch from `k3d-manager-v1.47.0`
**Risk:** high — decides whether origin JWT validation is a shown control for the web console (plan C8; outline item 3 is withdrawn on `fail` or all-`void`), and briefly exposes the scratch sshd on a hostname with no Access app during request (c)
**Implementer:** Luna (codex, `gpt-6-luna`), proposed
**Verifier:** Claude, from `## Acceptance` only; the live run is the redo of C8 in a sitting, by the operator
**Filed:** 2026-11-30
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "approved"
**Approval:** operator, 2026-11-30: "yes, please start plan 5's kit-fix child spec, and have Fable/Neon review. send intents back to me for review and approval"

## Why

In sitting 2 (2026-11-28) request (a) never sent a request: `cloudflared access ssh` opened a browser login and waited 9
minutes, and the kit printed `candidate-pass`. Request (c) reused (b)'s cached token, so it repeated (b), and the kit
printed `reached`. Both verdicts were wrong. A second problem sits under the first: with an Access app on the hostname,
the **edge** refuses a request without a JWT before the connector sees it, so (a) on that hostname can only ever be
`void`. The thing C8 must show, that the **connector** refuses a request without a valid JWT for the app's audience, needs a
request that gets past the edge without a JWT.

## Proof of the external behaviour (upstream source, cloudflared tag `2026.11.2`, the version installed on m4: `cloudflared version 2026.11.2 (built 2026-11-23T11:41:20Z)`; read 2026-11-30 by Claude via `gh api repos/cloudflare/cloudflared/contents/...?ref=2026.11.2`)

1. **The connector checks the JWT before an `ssh://` stream.** `proxy/proxy.go` `ProxyHTTP` (lines 105-185): after
   ingress rule matching, `applyIngressMiddleware` runs every handler of the rule (lines 88-101); only then does the
   `ingress.StreamBasedOriginProxy` case (the `ssh://` service) call `proxyStream`. A filtered request gets
   `WriteRespHeaders(result.StatusCode)` and the connector logs, through `logRequestError` (`proxy/logger.go:78-80`, error
   level), `request filtered by middleware handler (AccessJWTValidator) due to: <reason>`.
2. **The validator's three outcomes** (`ingress/middleware/jwtvalidator.go`):
   - no `Cf-Access-Jwt-Assertion` header → 403, reason `no access token in request` (lines 55-64);
   - a signature-valid JWT whose `aud` does not contain the configured AUD tag → 403, reason
     `Invalid token in jwt: [<aud>]` (lines 72-86; `SkipClientIDCheck: true` at line 39, so audience is checked only here);
   - a JWT that fails verification (bad signature, wrong issuer, expired) → `Handle` returns an error; `ProxyHTTP` logs
     `error while processing middleware handler AccessJWTValidator` and returns the error (no 403 written by cloudflared;
     the client sees whatever the edge returns for an origin error).
3. **Config reload line.** For a remotely managed tunnel, `orchestration/orchestrator.go:144` logs
   `Updated to new configuration` when a dashboard change is applied.
4. **The official client always logs in or reuses a token.** `carrier/carrier.go` `BuildAccessRequest` (lines 137-155)
   calls `token.FetchTokenWithRedirect`, which reuses a cached token or starts a browser login: the sitting-2 failure.
   **`cloudflared access token -app=<url>`** (`cmd/cloudflared/access/cmd.go` `generateToken`, lines 384-412) prints a cached
   token to stdout and exits non-zero with "Unable to find token…" when there is none; it never starts a login.
   `cloudflared access login <url>` starts one.
5. **Token files** (`token/path.go`): an app token is `~/.cloudflared/<app host>-<aud>-token`
   (`GenerateAppTokenFilePathFromURL`, line 31) and the org token `<auth domain>-org-token` (line 42). File names carry the AUD.
6. Edge behaviour for a public hostname of a tunnel that **no** Access app covers: requests go to the connector without
   Access (Cloudflare Access applies only to hostnames an Access application covers). For a covered hostname without a
   JWT, the edge answers with a redirect to `<team>.cloudflareaccess.com` (observed in sitting 2: the client's browser
   login). **Not proved before the sitting, and checked inside it instead:** that the edge passes a websocket upgrade on
   an uncovered `ssh://` route to the connector and returns 101; that it forwards a client-supplied
   `Cf-Access-Jwt-Assertion` on that hostname; that the dashboard accepts "Protect with Access" on a route with no Access
   app. The positive control (b2) below exercises all three: if any is false, (b2) is `void` and so are (a) and (d), never
   `pass`. The cost of a wrong assumption is a wasted sitting, not a wrong verdict.

## Change

### 1. Hostnames and the dashboard sequence

- **H1** — the throwaway hostname covered by the throwaway Access app (as today), route service `ssh://127.0.0.1:42723`,
  "Protect with Access" ON (team, AUD of the H1 app).
- **H2** — a second public hostname on the same throwaway tunnel, same service, covered by **no** Access app. **It does
  not exist until request (a)**: the operator adds the H2 route at the (a) prompt, with "Protect with Access" ON (team,
  H1's AUD). Adding the route is a config change, so the connector logs a reload, and H2 is never reachable unprotected
  before (a).
- **H3** — asked for only at the (d) prompt: a second throwaway Access app (own AUD) on a hostname that has a route on the
  same tunnel with service `http_status:404` (so `cloudflared access login https://H3` can resolve it and reach Access).

Every hostname is lowercased and must match `api.HOST_RE` (`scripts/lib/wcb_capture/api.py:19`); H1, H2 and H3 must
differ. A refusal at a hostname prompt is a `Refused` like today's.

### 2. No-login probe, `scripts/lib/wcb_capture/c8probe.py` (new; Python 3.9, stdlib only)

`probe(hostname, jwt=None, connect=None, timeout=15) -> dict`:

- Builds `ctx = _context()` (`ssl.create_default_context()`) on every call and opens
  `conn = (connect or http.client.HTTPSConnection)(hostname, 443, timeout=timeout, context=ctx)`.
- Sends `conn.putrequest('GET', '/', skip_accept_encoding=True)` with exactly these headers: `Host`,
  `Upgrade: websocket`, `Connection: Upgrade`, `Sec-WebSocket-Version: 13`,
  `Sec-WebSocket-Key: base64(16 random bytes)`, `User-Agent: k3dm-wcb-capture-c8`, and `Cf-Access-Jwt-Assertion` only when
  `jwt` is given. No cookies; redirects not followed.
- Returns `status` (int, or `None` with `error` set to the exception class name only), `access_login_redirect` (bool:
  status 3xx and `(urlsplit(Location).hostname or '').lower()` ends with `.cloudflareaccess.com`; `False` when `Location`
  is absent or relative), `cf_ray_present` (bool). No host, path, header value or body is returned. The connection is
  closed before returning. Nothing is read after a 101.
- Never disables TLS verification; the JWT appears in no return value, exception text or log.

### 3. `main_c8` flow (`scripts/lib/wcb_capture/c8c9.py`)

**Signature unchanged** (`main_c8(argv=None, runner=None, input_fn=input, output=print, sleeper=None, wait_for=None)`).
New behaviour is reached through module-level functions that tests monkeypatch: `c8probe.probe`, `_wait_reload(path,
offset, timeout)` and `_settle(paths, sleeper)`. Today's frame stays (close-tabs prompt, `up-c8`, `root-steps.log` wait,
scratch `HOME=<(1)>/cfhome`, byte-offset slices, `_write_safe`, `down`).

**Reload gate:** before printing a prompt that asks for a dashboard change, the kit records the connector log size;
after Return, `_wait_reload` waits up to 120 s for a line containing `Updated to new configuration` **after that
offset** (a line before it does not count). Slices for the request then start **after** the reload line, so reload
lines stay out of request slices.

**Settle:** after each request `_settle` polls `sshd.log` and `connector.log` (default `time.sleep`, 0.25 s steps, up to
2 s) until both sizes are unchanged for 0.5 s, then takes the end offsets.

Requests, in order:

- **(a)** prompt: add the H2 route now, service `ssh://127.0.0.1:42723`, "Protect with Access" ON with H1's AUD. Reload
  gate; if no reload, (a) is `void: config not updated` and the kit stops requesting (b2)-(d) (they are recorded
  `not run: config not updated`). Else `probe(H2)`.
- **(b)** unchanged: `cloudflared access ssh --hostname H1` under the scratch `HOME` (the operator logs in). Before (b)
  the kit deletes stale token files (§5).
- **(b2)** positive control on H2: `cloudflared access token --app=https://H1` (scratch `HOME`, runner,
  `isolation.check_cloudflared`), JWT accepted only if stdout stripped matches
  `^eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]*$`; then `probe(H2, jwt=h1)`. `not run: no token` otherwise.
- **(c)** prompt: turn "Protect with Access" OFF on the H2 route. Reload gate (`void: config not updated` on timeout, not
  sent). Else `probe(H2)`. Then prompt: turn it back ON; reload gate; if no reload, (d) is
  `not run: config not updated` and H2 counts as unprotected (§4).
- **(d)** asks whether to run (d); on `y`, prompts for H3 and tells the operator to run, in a second plain Terminal
  window (not tmux/screen), `HOME=<cfhome> cloudflared access login https://H3`, then press Return. Then
  `cloudflared access token --app=https://H3` as in (b2) and `probe(H2, jwt=h3)`. On `n`: `not run`.

Each JWT lives in one local variable; it is never printed, logged, put in argv or written, and the token command's
stdout is never stored. Runner exceptions record `type(exc).__name__` only.

### 4. Unprotected-H2 safety

From the (c) OFF prompt until a confirmed ON reload, the kit is in an "H2 unprotected" state. A `try/finally` around
everything after `up-c8` always submits `down` (once), deletes the scratch token files (§5), and, if the state is still
set, prints `H2 IS STILL UNPROTECTED: turn Protect with Access ON for <H2 shown on screen only> or delete the H2 route
now`. This also covers `Refused`, `OSError`, `ValueError` and `KeyboardInterrupt` (re-raised after cleanup for
`KeyboardInterrupt`). At the end the kit prints the clean-up list: delete the H2 route, the H3 route and the H3 app.

### 5. Scratch token files

Only regular files directly inside `<cfhome>/.cloudflared/` whose names end in `-token` or `-token.lock`. `cfhome` and
`cfhome/.cloudflared` must each `lstat` as a real directory (not a symlink) owned by the operator; each file is
`lstat`-checked (regular file, not a symlink) and passed through `isolation.check_write` before `unlink`. Nothing else in
`cfhome` (the connector's `HOME`) is touched. Deleted before (b) and in the `finally`.

### 6. Redaction before `_write_safe`

Artifacts must not hold a token, an AUD tag, the team name, or H1/H2/H3 (capture plan safety rule,
`docs/plans/v1.45.0-web-console-b-captures.md:39`). In `c8c9.py`, every text passed to `_write_safe` first goes through
`_scrub(text, hosts)`: each of H1/H2/H3 → `<h1>`/`<h2>`/`<h3>`; `Invalid token in jwt: [...]` →
`Invalid token in jwt: [<redacted:aud>]`; `"audTag":[...]` and `audTag=...` → redacted; any
`<label>.cloudflareaccess.com` → `<team>.cloudflareaccess.com`; any full JWT `eyJ…\.…\.…` (all three segments) →
`<redacted:token>`. `filters.py` and `scan.py` are not changed here; their two-segment JWT pattern is tracked as a
separate P3. The kit prints a line naming any artifact `_write_safe` withheld.

### 7. Verdicts and artifacts

`classify_c8` is replaced by `classify_c8_v2(results, sshd_slices, connector_slices, attempts)` (the old name is removed;
its only callers are `main_c8` and the tests). `FILTERED = 'request filtered by middleware handler (AccessJWTValidator)
due to: '`, `VERIFY_ERR = 'error while processing middleware handler AccessJWTValidator'`; `_connection` unchanged.

- **b:** `reached` if the sshd slice shows a connection; else `void`.
- **b2, c:** `reached` if probe status is 101 and the sshd slice shows a connection; else `void`.
- **a:** `fail` if the sshd slice shows a connection. Else `pass` if status 403, the connector slice contains
  `FILTERED + 'no access token in request'`, and b, b2 and c are `reached`. Else `void: edge` if
  `access_login_redirect` and no `AccessJWTValidator` text in the slice. Else `void`.
- **d:** `fail` if the sshd slice shows a connection. Else `pass` if status 403, the slice contains
  `FILTERED + 'Invalid token in jwt'`, and b2 and c are `reached`. Else `void: token not verified` if the slice contains
  `VERIFY_ERR`. Else `void: edge` as for (a). Else `void`, or the `not run…` value from `attempts`.
- **summary** (from a and d only): `origin JWT validation bypassed` if a or d is `fail`; else
  `origin JWT validation shown` if both are `pass`; else `origin JWT validation not shown`.
- **exit:** 0 for `shown` or `bypassed` (decisive); 3 for `not shown`; 2 for refusals (today).

Per request: `c8-<key>-client.txt` (probe: `status=`, `access_login_redirect=`, `cf_ray_present=`, `error=`; (b): `exit=`,
`error=`), `-sshd.txt`, `-connector.txt` written during the loop; **`c8-<key>-result.txt` written after classification**
with the verdict string; `c8-summary.txt` with every verdict and the summary. `c8-connector-hints.txt` is dropped.

### 8. Allowlist (`scripts/lib/wcb_capture/isolation.py`)

`check_cloudflared` gains exactly one shape: `['cloudflared', 'access', 'token', '--app=https://<host>']` where `<host>`
matches `api.HOST_RE` (copy the pattern; no import cycle), nothing after it, same `HOME`/`TUNNEL_TOKEN` environment
rules as `access ssh`. `login`, `--token`, extra arguments and every other shape stay refused. Because `isolation.py` is
staged into the root scratch with a checksum (`stage.py:24`, `rootd.py:22`), the how-to tells the operator to re-run
`stage` (and restart the root driver window) before the redo sitting.

### 9. Docs

- Parent `web-console-b-capture-kit.md` §1 argv list (`:94-98`) gains the `access token --app` shape; §8 is rewritten to
  §1-§7 above in short form.
- Capture plan `docs/plans/v1.45.0-web-console-b-captures.md` C8 (`:94`): (a)/(c)/(d) on H2 via the probe, (b2), the
  H2-created-at-(a) sequence; the Validity rule now names (b2).
- `docs/howto/web-console-b-captures.md` §3 (`:179-195`) and clean-up (`:266-279`), and the card (`:76-78`, `:93`): re-run
  `stage`; H2 created at (a) with Access ON; H3 app plus `http_status:404` route; the second-window `access login` at (d);
  turn-back-ON; clean-up of H2 route, H3 route and app; remove "(a)/(c) wait for the c8 probe fix".
- Bug doc: `**Fix:**` line pointing here; Status stays OPEN until the redo.

## Files

| File | Change |
|---|---|
| `scripts/lib/wcb_capture/c8probe.py` | new: `probe`, `_context` |
| `scripts/lib/wcb_capture/c8c9.py` | `main_c8` flow, `_wait_reload`, `_settle`, `_scrub`, token-file clean-up, `classify_c8_v2`, `_store_c8`, `_C8_STATES` |
| `scripts/lib/wcb_capture/isolation.py` | one allowlist shape (§8) |
| `scripts/tests/bin/test_wcb_capture_c8probe.py` | new |
| `scripts/tests/bin/test_wcb_capture_browser.py` | replace the c8 tests (`:32-91`) |
| `scripts/tests/bin/test_wcb_capture_root.py` | allowlist tests next to `:50-57`, `:752-766` |
| `scripts/tests/bin/test_wcb_capture_e2e.py` | c8 stubs: distinct hostnames (`:171-172`), monkeypatch `c8probe.probe` and `_wait_reload` (`:173`), (d) prompt text, argv assertion (`:230-233`); expected c8 exit stays 3 (`:221`) |
| `docs/plans/web-console-b-capture-kit.md`, `docs/plans/v1.45.0-web-console-b-captures.md` | §9 |
| `docs/howto/web-console-b-captures.md`, `docs/howto/web-console-b-captures-card.md` | §9 |
| `docs/bugs/2026-11-28-wcb-capture-c8-cannot-send-a-request-without-a-jwt.md` | `**Fix:**` line |

## Contract readers

- `cloudflared` argv allowlist: writer `isolation.py:101-122`; readers `c8c9.py` (`access ssh`, now `access token`),
  `supervisor.py:233-236` (`tunnel run`), tests `test_wcb_capture_root.py:50-57,752-766`, `test_wcb_capture_e2e.py:230-233`,
  parent §1 `:94-98`; staging `stage.py:24`, `rootd.py:22` (checksum: re-stage required).
- `c8` artifacts under `<(1)>/browser/`: writer `c8c9.py`; readers `test_wcb_capture_browser.py`, `test_wcb_capture_e2e.py`
  and Claude by hand. `collect.py` reads only `<(1)>/filtered/` (`collect.py:38-45`), not `browser/`.
- `classify_c8` → `classify_c8_v2`: callers `c8c9.py:main_c8`, `test_wcb_capture_browser.py:32-91`.
- `main_c8` signature and `__defaults__` patch (`test_wcb_capture_e2e.py:177`): unchanged.
- The `c8` root profile and `up-c8` (`rootd.py:19`, `requests.py:12`, `test_wcb_capture_root.py:675-690`): unchanged.
- Adjacent open P3 `docs/bugs/2026-11-28-wcb-capture-c8-cloudflared-guard-call-untested.md`: the new flow tests assert
  `check_cloudflared` is called for every `cloudflared` run, which closes it; note that in its doc.

## Tests

- **Probe** (fake `connect(hostname, port, timeout, context)`): exact header set with and without JWT (no `Cookie`, no
  `Accept-Encoding`); `Sec-WebSocket-Key` decodes to 16 bytes; the `context` passed has `verify_mode == CERT_REQUIRED` and
  `check_hostname`; 302 to `team.cloudflareaccess.com/...?kid=x` → `access_login_redirect=True`; relative or missing
  `Location` → `False`; 403 and 101 statuses; connection error → `status=None, error=<class name>`; the JWT is absent from
  the return value and its `repr`.
- **Classifier:** every row of §7 (fail beats pass; pass needs all named controls; `void: token not verified`; `void:
  edge`; summary bypassed/shown/not shown; exit codes).
- **Flow** (`main_c8` called with today's six parameters; `c8probe.probe`, `_wait_reload`, `_settle` monkeypatched with
  `raising=False` so the same tests also run on pre-fix code; fake runner, inputs and log files; `_write_safe` spied for
  the text passed in): no runner call has argv `access ssh` for (a), (b2), (c) or (d); (c) not sent when the reload line is
  missing or only before the offset (real `_wait_reload` on a temp log with `timeout=0`); (d) `not run: config not
  updated` when the turn-back-ON reload is missing, and the unprotected warning is printed; `finally` submits `down` and
  prints the warning when a `Refused` is raised during (c); no JWT segment (header, payload or signature) and no H1/H2/H3,
  AUD or team text in any text passed to `_write_safe`, in the output, or in any runner argv; token files deleted only
  under `cfhome/.cloudflared/` and only `*-token`/`*-token.lock` regular files (a symlinked directory → `Refused`);
  `check_cloudflared` called for every `cloudflared` run; hostname validation and distinctness (case-insensitive).
- **Allowlist:** `access token --app=https://h.example.com` allowed; `access login …`, `access token --app=https://h/x`,
  extra arguments, `-app=` without a valid host, and `TUNNEL_TOKEN` in env refused.

## What NOT to Do

- Do not use `cloudflared access ssh` for (a), (b2), (c) or (d); do not follow redirects in the probe.
- Do not disable or weaken TLS verification (`verify=False`, `CERT_NONE`, unverified contexts).
- Do not print, log, store or pass in argv any JWT; do not store the token command's stdout.
- Do not write H1/H2/H3, an AUD tag, the team name or a token into any artifact.
- Do not send (c) before its reload line appears after the prompt's offset; do not exit while H2 is unprotected without
  the warning and `down`.
- Do not follow symlinks when deleting token files; do not touch anything in `cfhome` but `*-token`/`*-token.lock` files.
- Do not change `main_c8`'s positional signature, the root driver, the `c8` sshd profile, `filters`, `scan`, `c9`, or other
  subcommands; in `isolation.py` add only the one shape in §8.
- Do not make any network request in tests (the probe and runner are always faked); Python 3.9 syntax and stdlib only.
- Do not make any Cloudflare or GitHub API call that writes; dashboard changes are the operator's.

## Acceptance

```yaml
must:
  - id: C8P-M1
    text: "Requests (a) and (d) go to the uncovered hostname H2 through the no-login probe and are pass only when the connector's AccessJWTValidator refusal line is in the request's slice, sshd shows no connection, and the controls (b), (b2) and (c) as named reached sshd; a verify error is never a pass"
  - id: C8P-M2
    text: "Every request that follows a dashboard change is sent only after a reload line appears after that prompt; H2 never exists unprotected before (a), and on any exit while H2 is unprotected the kit submits down and prints the warning"
  - id: C8P-M3
    text: "The how-to, card, capture plan C8 and the parent kit spec describe the new sequence, the re-stage, H3 and the clean-up"
must_not:
  - id: C8P-N1
    text: "Any of (a), (b2), (c) or (d) runs cloudflared access ssh or can start a browser login"
  - id: C8P-N2
    text: "A request with no connector refusal line, a redirect to cloudflareaccess.com, or a verify error is classified pass"
  - id: C8P-N3
    text: "A JWT segment, an AUD tag, the team name or H1/H2/H3 appears in any artifact, output line or argv, or the probe connects without certificate verification"
  - id: C8P-N4
    text: "Request (c) is sent when its reload line is missing or only before the prompt's offset"
evidence:
  - id: E-C8P-red
    proves: [C8P-N1, C8P-N2, C8P-N4]
    kind: offline
    command: "pre-fix c8c9.py with the new flow tests (monkeypatches raising=False): the test asserting no 'access ssh' argv for (a) fails on an assertion (pre-fix runs access ssh for every request); the test asserting (a) is not pass/candidate-pass with an empty slice fails (pre-fix writes 'a: candidate-pass' to c8-summary.txt); the test asserting (c) is not sent without a reload fails. Each red is an AssertionError, not a TypeError"
    intent: "On today's kit, the tests show the sitting-2 failure: (a) never sent a request and was still called a pass, and (c) ran before the dashboard change took effect."
  - id: E-C8P-green
    proves: [C8P-M1, C8P-M2, C8P-N3, C8P-N4]
    kind: offline
    command: "make test-pytest and make lint-python pass; the new probe, classifier, flow and allowlist tests pass under the land gate"
    intent: "The new c8 sends real no-login requests, checks itself with a positive control, waits for each dashboard change, cleans up even on failure, and never writes a token or name it must not keep."
  - id: E-C8P-mutants
    proves: [C8P-N1, C8P-N2, C8P-N3, C8P-N4]
    kind: offline
    command: "one at a time, each fails a named test: (a) pass without the refusal line; (b) pass on a cloudflareaccess.com redirect; (c) skip either reload wait; (d) count a reload line before the offset; (e) write the H3 JWT (all three segments) into c8-d-client.txt via _write_safe; (f) _context returns CERT_NONE; (g) send (a) to H1 instead of H2; (h) pass (a) with b2 missing; (i) VERIFY_ERR classified pass; (j) drop the finally down; (k) skip _scrub on the connector slice; (l) run (b2) via access ssh"
    intent: "Each way the new c8 could again report a false pass, leak a token or name, or leave H2 open, is caught by a test."
  - id: E-C8P-live
    proves: [C8P-M1, C8P-M2, C8P-M3]
    kind: live
    command: "operator, C8 redo sitting following the how-to (after re-running stage): c8 prints a verdict for each request with no browser login during (a)/(b2)/(c)/(d); (b2) reached; Claude reads the filtered connector slices and records C8 in the capture plan (shown, bypassed or not shown, with the slice lines)"
    intent: "In the redo sitting, C8 gives a real answer on whether the connector itself refuses requests without a valid Access token for the app."
interface:
  - "scripts/lib/wcb_capture/c8probe.py: probe(hostname, jwt=None, connect=None, timeout=15), _context()"
  - "scripts/lib/wcb_capture/c8c9.py: main_c8 (signature unchanged), classify_c8_v2(results, sshd_slices, connector_slices, attempts), _wait_reload(path, offset, timeout), _settle(paths, sleeper), _scrub(text, hosts)"
  - "scripts/lib/wcb_capture/isolation.py: check_cloudflared accepts access token --app=https://<host>"
```

## Land

`land --test "make test-pytest && make lint-python"` (covers every touched test file).

## Review log

Rev 2 (2026-11-30) after blind reviews by Fable (subagent, 2 blockers, 8 should-fix, 6 nits) and Neon (`v1470-wcb-c8probe-review-neon`,
6 blockers, 10 should-fix, 4 nits). Every finding was checked against the code and accepted:

| Finding | Change |
|---|---|
| Both: `isolation.check_cloudflared` refuses `access token` while rev 1 forbade changing `isolation` | §8 one allowlist shape, tests, re-stage note |
| Both: `__defaults__` is right-aligned; e2e would crash, share hostnames, make a real HTTPS call, wait 120 s | signature unchanged; module-level seams monkeypatched; e2e stubs listed |
| Both: no positive control on H2; misconfigured H2 or a stripped header gives a false `shown` | (b2) H1's JWT to H2 must reach sshd; (a) and (d) pass require it |
| Both: `VERIFY_ERR` counted as pass | `void: token not verified` |
| Neon: AUD, team and H2/H3 written to artifacts; JWT signature segment survives the filter | §6 `_scrub`; filters gap tracked as separate P3 |
| Fable S1: (a) had no reload gate | H2 created at (a) with Access ON; reload gate on (a) |
| Both: no settle before end offsets | §3 `_settle` |
| Both: no cleanup on failure while H2 unprotected | §4 `try/finally` |
| Both: token-file deletion unsafe or kills the H3 login | §5 exact pattern, lstat, H3 login at the (d) prompt |
| Neon: H3 needs a route to resolve | H3 route with `http_status:404` |
| Neon: summary/exit wrong when (b) reached but (a)/(d) void; result.txt written before classification | summary from a and d only; result.txt after classification |
| Both: banner unreadable after 101 (http.client length 0, websocket framing) | banner dropped; nothing read after 101 |
| Both: E-C8P-red would fail on TypeError; mutant (e)/(f) untestable | red via unchanged signature and `raising=False` patches; `_write_safe` spied; `connect(..., context)` defined; mutants (g)-(l) added |
| Both: loose hostname validation | `api.HOST_RE`, lowercased, distinct |
| Neon: rev 1's `collect.py` claim wrong; Python 3.9 rule; Accept-Encoding; Sec-WebSocket-Key format; H3 prompted up front | corrected |
