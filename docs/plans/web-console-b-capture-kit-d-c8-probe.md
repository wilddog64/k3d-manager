# Web Console B capture kit — child d: c8 sends real no-JWT requests (no-login probe, uncovered second hostname)

**Status:** DRAFT — awaiting Fable and Neon blind reviews, then intent approval
**Parent:** [`web-console-b-capture-kit.md`](web-console-b-capture-kit.md) §8 (enabling work of v1.47.0 plan 5, [`v1.45.0-web-console-b-captures.md`](v1.45.0-web-console-b-captures.md) C8; no release slot)
**Bug:** [`docs/bugs/2026-11-28-wcb-capture-c8-cannot-send-a-request-without-a-jwt.md`](../bugs/2026-11-28-wcb-capture-c8-cannot-send-a-request-without-a-jwt.md) (P2; Argon classified P1)
**Branch:** task branch from `k3d-manager-v1.47.0`
**Risk:** high — decides whether origin JWT validation is a shown control for the web console (plan C8; outline item 3 is withdrawn on `fail` or all-`void`), and briefly exposes the scratch sshd on a hostname with no Access app during request (c)
**Implementer:** Luna (codex, `gpt-6-luna`), proposed
**Verifier:** Claude, from `## Acceptance` only; the live run is the redo of C8 in a sitting, by the operator
**Filed:** 2026-11-30
**Intent approved:** pending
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
5. Edge behaviour for a public hostname of a tunnel that **no** Access app covers: requests go to the connector without
   Access (Cloudflare Access applies only to hostnames an Access application covers). For a covered hostname without a
   JWT, the edge answers with a redirect to `<team>.cloudflareaccess.com` (observed in sitting 2: the client's browser
   login). The probe records both, so a wrong assumption shows as `void`, never as `pass`.

## Change

### 1. Two hostnames on the throwaway tunnel

The redo uses **H1**, the throwaway hostname covered by the throwaway Access app (as today), and **H2**, a second public
hostname on the same throwaway tunnel, same service `ssh://127.0.0.1:42723`, covered by **no** Access app. Both routes
carry the same "Protect with Access" setting (team name, AUD of the H1 app) whenever a request says "Access required
ON". `c8` prompts for H1, H2 and (for (d)) the second app's hostname H3, each validated like today's hostname
(non-empty, no whitespace, `/` or control characters), all three distinct.

### 2. No-login probe, `scripts/lib/wcb_capture/c8probe.py` (new)

`probe(hostname, jwt=None, connect=None, timeout=15) -> dict`:

- One HTTPS request with the standard library (`http.client.HTTPSConnection(hostname, 443, timeout=timeout,
  context=ssl.create_default_context())`): `GET /` with `Host`, `Upgrade: websocket`, `Connection: Upgrade`,
  `Sec-WebSocket-Version: 13`, a random `Sec-WebSocket-Key`, `User-Agent: k3dm-wcb-capture-c8`, and
  `Cf-Access-Jwt-Assertion: <jwt>` only when `jwt` is given. No cookies, no other headers, redirects not followed.
- Returns `status` (int, or `None` on a connection error with `error` set to the exception class name only),
  `location_host` and `location_path` (from `Location`, query and fragment dropped), `cf_ray_present` (bool), `server`
  header, and for status 101 `banner`: up to 64 bytes read within 3 s, decoded with `errors='replace'`, kept only if it
  starts with `SSH-`; otherwise `banner: None`. The connection is closed before returning.
- Never disables TLS verification; never writes the JWT anywhere; the returned dict never contains it.
- `connect` is a test seam (a callable returning a connection-like object); production passes `None`.

### 3. `main_c8` request flow (`scripts/lib/wcb_capture/c8c9.py`)

Keeps today's frame (close-tabs prompt, `up-c8`, `root-steps.log` wait, scratch `HOME=<(1)>/cfhome`, byte-offset
slices of `sshd.log` and `connector.log` around each request, `_write_safe` for every artifact, `down` at the end). The
requests become:

- **(a)** operator sets Access required **ON** on both routes; `probe(H2)`.
- **(b)** unchanged: `cloudflared access ssh --hostname H1` under the scratch `HOME` (the operator logs in). Before (b) the
  kit deletes `cfhome/.cloudflared/` token files from earlier runs (after `isolation.check_write`), so (b) always shows a
  fresh login.
- **(c)** operator sets Access required **OFF** on the H2 route. The kit records the connector log size at the prompt,
  then waits up to 120 s for `Updated to new configuration` to appear after that offset; if it does not, (c) is recorded
  `void: config not updated` and not sent. Otherwise `probe(H2)`. Immediately after (c), the kit prints
  `Turn Access required back ON for H2 now` and waits for the same log line again (120 s) before (d); if it does not
  appear, (d) is recorded `not run: config not updated` and the summary prints that H2 is still unprotected.
- **(d)** asks whether the operator logged in to the second app (H3) under the scratch `HOME`
  (`HOME=<cfhome> cloudflared access login https://H3`, the how-to step). On `y`, the kit runs
  `cloudflared access token -app=https://H3` with `HOME=<cfhome>` through the existing runner and
  `isolation.check_cloudflared`, `capture_output=True`; stdout, stripped, is the JWT only if it matches
  `^eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]*$`, else (d) is `not run: no token`. Then `probe(H2, jwt=token)`. The
  token lives in one local variable; it is never printed, logged, passed in argv or written (the token command's
  stdout is not stored; its stderr goes through `_write_safe` like other client text).
- At the end the kit prints the clean-up steps: delete the H2 route and the H3 app.

Per request the kit stores `c8-<key>-client.txt` (for probes: `status=`, `location_host=`, `location_path=`,
`cf_ray_present=`, `server=`, `banner=`, `error=`; for (b): `exit=` and `error=` as today), plus the existing
`-sshd.txt`, `-connector.txt`, `-result.txt`.

### 4. Verdicts, `classify_c8(results, sshd_slices, connector_slices, attempts)`

`_connection` (sshd `Connection from` / `Accepted `) is unchanged. `FILTERED = 'request filtered by middleware handler
(AccessJWTValidator) due to: '`; `VERIFY_ERR = 'error while processing middleware handler AccessJWTValidator'`.

- **b:** `reached` if the sshd slice shows a connection, else `void`.
- **c:** `reached` if probe status is 101 **and** the sshd slice shows a connection; else `void`.
- **a:** `fail` if the sshd slice shows a connection. Else `pass` if status is 403, the connector slice contains
  `FILTERED + 'no access token in request'`, and both b and c are `reached`. Else `void: edge` if the connector slice is
  empty and `location_host` ends with `.cloudflareaccess.com` (H2 is covered by an Access app or the edge stopped it).
  Else `void`.
- **d:** `fail` if the sshd slice shows a connection. Else `pass` if b and c are `reached` and either (status 403 and the
  connector slice contains `FILTERED + 'Invalid token in jwt'`) or the connector slice contains `VERIFY_ERR`; the stored
  result names which (`pass (audience)` or `pass (verify error)`). Else `void`, or `not run` from `attempts`.
- `summary`: `origin JWT validation not shown` when every key is `void…` or `not run…`; `origin JWT validation shown`
  when a and d are both `pass`; else `review connector slices`.
- Exit code: 3 when the summary is `origin JWT validation not shown`, else 0 (today's rule).

`candidate-pass` is removed: the connector's refusal line is now known from source (proof 1-2), so the kit checks it.
Claude still reads the filtered slices before the plan records C8.

### 5. Docs

- Parent `web-console-b-capture-kit.md` §8: replace the (a)-(d) paragraph and the three verdict bullets with §1-§4 above
  in short form, and drop "the shape of a request arrived line has never been captured".
- `docs/howto/web-console-b-captures.md` §3 (line ~179) and `docs/howto/web-console-b-captures-card.md` (line ~76): add the
  H2 route (same service, no Access app; Protect with Access set like H1), the H3 app for (d) with the `cloudflared access
  login` step under the scratch `HOME`, the turn-back-ON step after (c), and the clean-up of H2 and H3; remove "(a)/(c)
  wait for the c8 probe fix".
- Bug doc: Status stays OPEN until the redo; add `**Fix:**` pointing here.

## Files

| File | Change |
|---|---|
| `scripts/lib/wcb_capture/c8probe.py` | new: `probe` |
| `scripts/lib/wcb_capture/c8c9.py` | `main_c8` flow, `classify_c8`, `_store_c8` fields |
| `scripts/tests/bin/test_wcb_capture_browser.py` | update the `classify_c8` and `main_c8` tests (`:32-91`) to the new signature and flow; new tests below |
| `scripts/tests/bin/test_wcb_capture_c8probe.py` | new: probe tests |
| `scripts/tests/bin/test_wcb_capture_e2e.py` | keep the e2e run green (`:122`, `:177`, `:220-221`: the `c8` stub and its expected exit 3) |
| `docs/plans/web-console-b-capture-kit.md` | §8 |
| `docs/howto/web-console-b-captures.md`, `docs/howto/web-console-b-captures-card.md` | §5 |
| `docs/bugs/2026-11-28-wcb-capture-c8-cannot-send-a-request-without-a-jwt.md` | `**Fix:**` line |

## Contract readers

- `c8` artifacts under `<(1)>/browser/` (`c8-<key>-client.txt`, `-sshd.txt`, `-connector.txt`, `-result.txt`,
  `c8-summary.txt`, `c8-connector-hints.txt`): writer `c8c9.py` `_store_c8`, `main_c8`; readers
  `scripts/tests/bin/test_wcb_capture_browser.py:75-80` (field names change for probe requests: tests updated), and
  Claude by hand. `collect.py` copies the browser folder without parsing c8 files (grep `c8-` in `scripts/lib/wcb_capture/`:
  only `c8c9.py`).
- `classify_c8` signature: callers `c8c9.py:main_c8` and `test_wcb_capture_browser.py:32-91` only.
- The `c8` root profile and `up-c8` request (`rootd.py:19`, `requests.py:12`, `test_wcb_capture_root.py:675-690`):
  unchanged.
- `main_c8.__defaults__` patched by `test_wcb_capture_e2e.py:177` (positional: `argv, runner, input_fn, output, sleeper,
  wait_for`): new keyword parameters (`probe_fn`, `log_wait`) go **after** these six so the patch stays valid.

## Tests

Probe (`test_wcb_capture_c8probe.py`, fake connection through `connect`): headers sent exactly as §2 (with and without
the JWT; no `Cookie`); 302 with `Location: https://team.cloudflareaccess.com/cdn-cgi/access/login/h2?kid=x` gives
`location_host='team.cloudflareaccess.com'` and no query; 403 gives `status=403`; 101 with `SSH-2.0-OpenSSH_10.2\r\n` gives
the banner, with other bytes gives `banner=None`; a connection error gives `status=None, error='<class name>'`; the
returned dict and its `repr` never contain the JWT; the default context verifies certificates (`check_hostname` true,
`verify_mode == CERT_REQUIRED`).

Classifier: each verdict row of §4, including `fail` beats everything, `pass` needs both controls, `void: edge` for a
redirect to `*.cloudflareaccess.com`, `pass (verify error)`, all-void summary and exit 3.

Flow (`main_c8` with fake runner, probe, inputs, log files): (c) not sent and `void: config not updated` when the reload
line does not appear after the prompt offset (a line **before** the offset does not count); (d) `not run: config not
updated` and the "still unprotected" message when the second reload line is missing; the token command's stdout never
appears in any artifact, in the output, or in any argv (assert across every written file and every recorded runner
call); (d) `not run: no token` for empty or non-JWT stdout; earlier `cfhome/.cloudflared/` token files are deleted before
(b) and nothing outside `cfhome` is touched; the three hostnames are validated and must be distinct.

## What NOT to Do

- Do not use `cloudflared access ssh` for (a), (c) or (d), and do not follow redirects in the probe.
- Do not disable or weaken TLS verification; do not add `verify=False`, `CERT_NONE` or an unverified context.
- Do not print, log, store or pass in argv the (d) token; do not store the token command's stdout.
- Do not send (c) before the reload line appears after the prompt's offset.
- Do not change the root driver, the `c8` sshd profile, `isolation`, `filters`, `scan`, `c9`, or other subcommands.
- Do not make any Cloudflare or GitHub API call that writes; the kit performs no dashboard change (the operator does).

## Acceptance

```yaml
must:
  - id: C8P-M1
    text: "Requests (a) and (d) go to the uncovered hostname H2 through the no-login probe and are classified pass only when the connector's AccessJWTValidator refusal line is in the request's slice, sshd shows no connection, and controls (b) and (c) reached sshd"
  - id: C8P-M2
    text: "Request (c) is sent only after the connector logs 'Updated to new configuration' after the prompt, and the kit makes the operator turn H2's Access back on (and checks the reload) before (d)"
  - id: C8P-M3
    text: "The how-to and card describe H2, H3, the turn-back-on step and the clean-up; the parent's section 8 matches the new flow"
must_not:
  - id: C8P-N1
    text: "Any request (a), (c) or (d) runs cloudflared access ssh or can start a browser login"
  - id: C8P-N2
    text: "A request with no connector refusal line, or a redirect to cloudflareaccess.com, is classified pass or reached"
  - id: C8P-N3
    text: "The (d) token appears in any artifact, output line or argv, or the probe connects without certificate verification"
  - id: C8P-N4
    text: "Request (c) is sent when the reload line is missing or only before the prompt's offset"
evidence:
  - id: E-C8P-red
    proves: [C8P-N1, C8P-N2]
    kind: offline
    command: "pre-fix c8c9.py with the new tests: the flow test that asserts no 'access ssh' argv for (a)/(c)/(d) fails, and the classifier test that requires the refusal line for pass fails (pre-fix gives candidate-pass on an empty slice)"
    intent: "On today's kit, the tests show the sitting-2 failure: (a) never sent a request and was still called a pass."
  - id: E-C8P-green
    proves: [C8P-M1, C8P-M2, C8P-N3, C8P-N4]
    kind: offline
    command: "make test-pytest and make lint-python pass; the new probe, classifier and flow tests pass under the land gate"
    intent: "The new c8 sends real no-login requests, waits for the dashboard change to take effect, and never leaks the second app's token."
  - id: E-C8P-mutants
    proves: [C8P-N2, C8P-N3, C8P-N4]
    kind: offline
    command: "one at a time, each fails a named test: (a) pass without the refusal line; (b) classify a cloudflareaccess.com redirect as pass; (c) skip the reload wait; (d) count a reload line before the offset; (e) write the token into c8-d-client.txt; (f) build the probe context with CERT_NONE"
    intent: "Each way the new c8 could again report a false pass, or leak a token, is caught by a test."
  - id: E-C8P-live
    proves: [C8P-M1, C8P-M2, C8P-M3]
    kind: live
    command: "operator, C8 redo sitting following the how-to: c8 prints a verdict for each of (a)-(d) with no browser login during (a)/(c)/(d); Claude reads the filtered connector slices and records C8 in the capture plan (pass, fail or void, with the slice lines)"
    intent: "In the redo sitting, C8 gives a real answer on whether the connector itself refuses requests without a valid Access token."
interface:
  - "scripts/lib/wcb_capture/c8probe.py: probe(hostname, jwt=None, connect=None, timeout=15)"
  - "scripts/lib/wcb_capture/c8c9.py: classify_c8(results, sshd_slices, connector_slices, attempts), main_c8(argv, runner, input_fn, output, sleeper, wait_for, probe_fn=None, log_wait=None)"
```

## Land

`land --test "make test-pytest && make lint-python"` (covers every touched test file).
