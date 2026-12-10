# tw-stock-demo v0.0.21 child F — demo-host Grafana over tailnet HTTPS (HTTP/2) with gzip

**Status:** LANDED — tw-stock-demo@d2ecfee9 (auto: land 2026-12-09; verify pending); rev 3, 2026-12-10 (Claude); Fable + Neon blind reviews folded in; intents pending
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`; builds on children A (bootstrap), C (one-command install), D (AppArmor), E (KUBECONFIG export)
**Approval:** operator 2026-12-10: "the browser is a common for human to view and see what happen. so can you spec out the proposal changes and have Fable/Neon review then send me an intents?"
**Intent approved:** operator, 2026-12-10
**Intent approval words:** "all approved" (operator, 2026-12-10, answering: approve E1/E2 for child F, E1/E2 for child G, and the two Cloudflare ranges in the identifier-scan test)
**Repo / branch:** `tw-stock-demo`, `v0.0.21` (base `3a7c723`)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Risk:** medium (adds a tailnet listener on the customer-facing host; Grafana config change)

## Goal

The operator watches the demo in a browser from the US; the VM is in Taiwan (164 ms round trip, direct Tailscale path,
VM idle — measured 2026-12-10). Grafana sends every response uncompressed over plain HTTP/1.1, so each page pays many
long round trips at full size. Make the browser path fast enough for demos and live checks:

1. **gzip:** Grafana compresses responses.
2. **HTTPS + HTTP/2 on the tailnet:** Tailscale Serve terminates TLS with the tailnet certificate and proxies to the
   Grafana NodePort, so the browser gets `https://<machine>.<tailnet DNS name>/` with HTTP/2 (one connection).

Nothing becomes public: Serve is tailnet-only and Funnel stays off. The existing `http://<tailnet IP>:30300` path stays.

## Context (tw-stock-demo `v0.0.21` @ `3a7c723`)

- `deploy/demo-host/app/grafana.yaml:36-46` — Grafana env (no `GF_SERVER_ENABLE_GZIP`); NodePort 30300 (`:80-87`). Demo-host only.
- `deploy/demo-host/k3s-config.yaml` — `kube-proxy-arg: ["nodeport-addresses=TS_IP/32"]`: the NodePort answers only on the VM's tailnet IPv4 (live 2026-12-10, curl run **on the VM**: tailnet IP → 200; `127.0.0.1:30300` and the LAN address refuse).
- `deploy/demo-host/bootstrap.sh` — `preflight` (`:66-84`) sets/validates `TS_IP`; `install_host` (`:208-223`); `check_cluster` (`:225-336`, no `preflight`, no `TS_IP`); dispatcher `:337-344`; `set -euo pipefail`.
- `deploy/demo-host/install-remote.sh:66-80` — phase 2 runs `bootstrap.sh install && bootstrap.sh check` over `ssh -t`; phase 3 runs `deploy.sh deploy` then `deploy.sh status` as the deployer (no sudo, no tty). **Grafana is deployed only in phase 3**, so any Grafana-response check belongs after phase 3, not in `bootstrap.sh check` (both reviewers, BLOCKING in rev 1).
- `deploy/demo-host/deploy.sh:237` — dispatcher (`status` → `run_status`, a record read).
- Existing scans that constrain the new text: `tests/test_demo_host_install_remote.py:346-351` (README and install-remote: no IPv4, no `.ts.net`, no host alias); `tests/test_demo_host.py:931-941` (every file under `deploy/demo-host/`: IPs only from `allowed_ips`, dotted lowercase words only from `allowed_hosts` — e.g. `json.load`, `sys.stdin`, `d.get` would fail).
- `deploy/demo-host/README.md:20-25` — tailnet policy grants `group:operator` → `tag:kgi` on TCP 30300 only.
- Demo host (read-only, 2026-12-10): Tailscale 1.106.4; `CertDomains: null`; no Serve config; a non-root user can run `tailscale ip -4`, `tailscale status --json --peers=false` and `tailscale serve status --json` (rc 0); curl 8.18.0; `/usr/bin/timeout`, `/usr/bin/python3`.

## Proofs (external behaviour, before dispatch)

| # | Claim | Proof |
|---|---|---|
| P1 | `GF_SERVER_ENABLE_GZIP=true` makes the pinned Grafana gzip HTML, JS and API responses | m4, 2026-12-10T02:24Z, `grafana/grafana:12.4.15@sha256:2894082f…`: `false` → login 47157 B, no `content-encoding`; `true` → login 10294 B `gzip`, JS 31816 B `gzip`, `/api/health` `gzip`. Grafana `pkg/middleware/gziper.go:43-53` skip-list does not cover `/api/health` or `/api/ds/query` (Fable, v12.4.15) |
| P2 | Serve's HTTPS listener negotiates HTTP/2 | tailscale `v1.106.4`: `ipn/ipnlocal/cert.go:164-165` `serveTLSNextProtos()` = `{"h2","http/1.1"}`, used at `serve.go:682` |
| P3 | Serve may proxy to a non-localhost IP target | `ipn/serve.go:811-826` `ExpandProxyTargetValue` |
| P4 | Host header preserved; Grafana CSRF and Live websocket accept Origin == Host | `ipn/ipnlocal/serve.go:1018` `r.Out.Host = r.In.Host`, `:1160-1165` X-Forwarded-*; Grafana `pkg/middleware/csrf/csrf.go:97-136`, `pkg/services/live/live.go:550` (Fable) |
| P5 | CLI and JSON shape | `cmd/tailscale/cli/serve_v2.go:241-243` `--bg`, `--https=<port>`; `ipn/serve.go:42-77` ServeConfig: `TCP map[uint16]*TCPPortHandler`, `Web map[HostPort]*WebServerConfig`, `Services map[…]`, `AllowFunnel map[HostPort]bool`, `Foreground map[string]*ServeConfig`; `serve status --json` marshals the whole config (`serve_legacy.go:620-631`); `Self.DNSName` has a trailing dot, `CertDomains` list (`ipnstate.go:75,253-255`) |
| P6 | Remote tailnet peers reach Serve on 443 with ufw default-deny: tailscaled's netstack takes TCP to the local tailnet IP on a served port before the kernel | `wgengine/netstack/netstack.go:1298-1323` `shouldProcessInbound`: `isLocal && lb.ShouldInterceptTCPPort(dport)` → handled in netstack. The VM itself reaches Serve through tailscaled's per-IP host listener (`ipn/ipnlocal/serve.go:118-127`, Fable). Live confirmation in E2 |
| P7 | Without the HTTPS capability `tailscale serve` can block on an interactive prompt or exit 0 having done nothing | `serve_legacy.go:797-840` `enableFeatureInteractive`, called from `serve_v2.go:472` (Fable) → bounded with `timeout` and stdin closed; the validator catches the exit-0 case |
| P8 | First TLS handshake triggers certificate issuance (lazy) — timing not measured | Both reviewers → install warms the certificate with bounded retries |

## Change

### §1 gzip — `deploy/demo-host/app/grafana.yaml`

Add after `GF_LOG_MODE` (`:38`): `- {name: GF_SERVER_ENABLE_GZIP, value: "true"}`. No other env change.

### §2 bootstrap install — `deploy/demo-host/bootstrap.sh`

`install_tailscale_serve` starts with `command -v python3 >/dev/null || fail 'python3 is required'` and the same for `timeout` and `curl` (not in `preflight`, which `renew-token` and `test_bootstrap_preflight_refuses` also run; matches `install_apparmor_profile`).
New functions (bash 3.2; every external call guarded so `set -e` never exits without a FAIL/fail message):

- `tailnet_name` — reads `tailscale status --json --peers=false`, prints `Self.DNSName` without the trailing dot; returns 1
  on read/parse failure or unless the name matches
  `^[a-z0-9]([a-z0-9-]*[a-z0-9])?\.[a-z0-9]([a-z0-9-]*[a-z0-9])?\.ts\.net$`.
- `serve_config_ok <name> <ip>` — reads `tailscale serve status --json` on stdin of an inline Python validator and
  returns 0 only when the config is exactly: `TCP == {"443": {"HTTPS": true}}`;
  `Web == {"<name>:443": {"Handlers": {"/": {"Proxy": "http://<ip>:30300"}}}}`; `AllowFunnel` absent, empty or all
  false; `Foreground` absent or empty; `Services` absent or empty; no other top-level key with a non-empty value.
- `install_tailscale_serve` (called last in `install_host`, after `write_deployer_kubeconfig`):
  1. `name=$(tailnet_name)` else `fail 'cannot read the tailnet name'`.
  2. `CertDomains` (guarded read captured into a variable first — no pipe into `grep -q` under `pipefail`) must contain `name` exactly (`grep -Fxq -- "$name" <<< "$domains"`, or the membership test inside the Python), else
     `fail 'HTTPS certificates are not enabled for this tailnet (admin console: DNS, HTTPS Certificates)'` — before any serve call.
  3. `timeout 60 tailscale serve --bg --https=443 "http://$TS_IP:30300" </dev/null` else `fail 'tailscale serve failed or timed out'`.
  4. `serve_config_ok "$name" "$TS_IP"` else `fail 'tailscale serve config is not the expected tailnet-only HTTPS proxy'`.
  5. Certificate warm-up: up to 3 tries, `sleep 10` between failed tries, of `curl -sS --max-time 60 --resolve "$name:443:$TS_IP" -o /dev/null "https://$name/"` (no `-w`, nothing printed);
     success when curl exits 0 (TLS verified; any HTTP status, since Grafana may not be deployed yet); else
     `fail 'tailnet HTTPS certificate not ready'`. TLS verification stays on.

**Inline Python rule (existing scan, unchanged):** the scan at `tests/test_demo_host.py:931-941` must stay green with
no edit. Use `from json import load` / `from sys import stdin, argv` style imports and only subscripts, `in`,
comparisons and builtins — no `name.attr` with a lowercase name (`json.load`, `sys.stdin`, `d.get`, `s.rstrip` all fail
it); `sys.argv` is the one allowed dotted word. The same rule applies to `deploy.sh` (§4) and to comments (e.g. write `DNSName`, never `Self.DNSName`).

### §3 bootstrap check — `check_cluster`

One new line before the namespace loop (guarded; FAIL increments `failures`):
`PASS|FAIL: Tailscale Serve is the tailnet-only HTTPS proxy (Funnel off)` — `ip=$(tailscale ip -4)`, `name=$(tailnet_name)`,
`serve_config_ok "$name" "$ip"`; any failure (read, parse, mismatch) → FAIL. No Grafana request here (Grafana may not
be deployed yet in phase 2).

### §4 post-deploy browser check — `deploy.sh browser-check` (new subcommand, runs as the deployer, no sudo)

Prints two lines and exits non-zero if either fails:

- `ip=$(tailscale ip -4)`, `name` from `tailscale status --json --peers=false` (same regex as §2; guarded), then one request:
  `curl -sS --max-time 30 --http2 --resolve "$name:443:$ip" -H 'Accept-Encoding: gzip' -o /dev/null -w '%{http_code} %{http_version} %header{content-encoding}' "https://$name/api/health"`.
- `PASS|FAIL: grafana HTTPS over tailnet (HTTP/2)` — PASS iff code `200` and version `2`.
- `PASS|FAIL: grafana responses gzip-compressed` — PASS iff code `200` and encoding `gzip`.
- curl failure or missing name/IP → both lines FAIL. Never `-k`/`--insecure`.
- Dispatcher and `usage` gain `browser-check` (no arguments).

### §5 one command — `deploy/demo-host/install-remote.sh` phase 3

After the `status` row is PASS, run `remote "$base && bash deploy/demo-host/deploy.sh browser-check"`; on non-zero
use the existing `record 3 "$rc"` (row 3 becomes `FAIL (rc N)`). No other change to install-remote.

### §6 README — `deploy/demo-host/README.md`

Write the address as `https://<machine>.<tailnet DNS name>/` — never the literal tailnet suffix, an IP or the host alias (scan at `test_demo_host_install_remote.py:346-351`).

- Prerequisite: enable **HTTPS Certificates** in the Tailscale admin console (DNS page). Note: issuing the certificate
  publishes the machine's tailnet DNS name in public Certificate Transparency logs (the name only; the listener stays tailnet-only).
- Tailnet policy: add TCP 443 to the existing `group:operator` → `tag:kgi` grant.
- Operator's Mac needs Tailscale DNS on: `tailscale set --accept-dns=true`.
- `deploy.sh browser-check` described; Serve also listens on the tailnet IPv6 address and adds `Tailscale-User-*`
  headers, which Grafana ignores (auth proxy off).
- Uninstall: `tailscale serve --https=443 off`, and remove TCP 443 from the tailnet grant.

### §7 CHANGELOG — one line under `## v0.0.21 (unreleased)`

"Serve demo-host Grafana over tailnet HTTPS (HTTP/2) with gzip; add deploy.sh browser-check."

## What NOT to do

- No Funnel, no public listener, no change to k3s `nodeport-addresses`, the NodePort, ufw rules or the public probe list.
- No `GF_SERVER_ROOT_URL`/`GF_SERVER_DOMAIN`; no tailnet name, IP or host alias in any repo file.
- No change to `kgi-collector`, AppArmor, `deploy.sh deploy`/rollback logic, or install-remote beyond §5.
- No assertion change in any existing test (including both identifier scans) except the two `test_demo_host_install_remote.py` lines in ## Files; other existing-test edits are only the stub edits listed.
- No `memory-bank/`, PR, hook skipping, or files outside ## Files.

## Files

| File | Change |
|---|---|
| `deploy/demo-host/app/grafana.yaml` | §1 |
| `deploy/demo-host/bootstrap.sh` | §2, §3 |
| `deploy/demo-host/deploy.sh` | §4 |
| `deploy/demo-host/install-remote.sh` | §5 |
| `deploy/demo-host/README.md` | §6 |
| `CHANGELOG.md` | §7 |
| `tests/test_demo_host_https.py` | new (tests below) |
| `tests/test_demo_host_install_remote.py` | **scope exception (approved, operator 2026-12-10: "updating test_demo_host_install_remote.py, and replace two approved test range approved"):** `:181` `len(x.calls())==3` → `==4`; `:304` expected list gains `"browser-check"` after `"status"`. Nothing else |
| `tests/test_demo_host.py` | stub-only: `test_bootstrap_kubeconfig_write` (`:789-822`) `tailscale` stub (`:799`) also answers `status --json --peers=false` (`Self.DNSName` `demo.example-tailnet.ts.net.`, `CertDomains` `["demo.example-tailnet.ts.net"]`), `serve --bg …` (exit 0, logged), `serve status --json` (valid config); add `timeout` (pass-through) and `curl` (exit 0) stubs. `test_check_cluster_skips_egress_when_probe_not_ready` (`:850-875`) gets a `tailscale` stub answering `ip -4`, `status --json --peers=false`, `serve status --json` (valid). `:829` unchanged (preflight only) |
| `tests/test_demo_host_apparmor.py` | stub-only: install-path command strings (`:99`, `:112`) add `install_tailscale_serve() { :; };`; the `check_cluster` test (`:120-143`) gets the same `tailscale` stub |

Any other existing test that needs a change: stop and report (frozen-spec rule).

## Contract readers

- **TCP 443 on the VM's tailnet addresses (new listener, writer `install_tailscale_serve`):** readers — operator's browser; `deploy.sh browser-check`; tailnet policy (README, admin console). Public probe (`install-remote.sh:112`) checks the public address: unchanged.
- **Grafana env `GF_SERVER_ENABLE_GZIP` (writer `grafana.yaml`):** reader Grafana; demo-host overlay only (test 1 asserts the hub render lacks it).
- **`deploy.sh` subcommand `browser-check` (new):** writer `deploy.sh`; reader `install-remote.sh` phase 3 (§5); README.
- **Bootstrap check line (one new):** operator; `install-remote.sh` reads only the exit status.
- **Tailscale Serve config on the host:** writer `install_tailscale_serve`; readers `check_cluster`, `browser-check` (indirectly); removed by README uninstall.

## New tests (`tests/test_demo_host_https.py`)

Stub `tailscale`, `curl`, `timeout` (logs then execs the rest); `python3` real. Fixtures: `demo.example-tailnet.ts.net`, `100.100.1.2`. Serve-status fixtures use the real shape (P5), e.g. `{"TCP":{"443":{"HTTPS":true}},"Web":{"demo.example-tailnet.ts.net:443":{"Handlers":{"/":{"Proxy":"http://100.100.1.2:30300"}}}}}`.

1. `test_grafana_gzip_enabled_on_demo_host_only` — overlay render: grafana env has `GF_SERVER_ENABLE_GZIP=true` exactly once; root (hub) render has none.
2. `test_install_configures_tailnet_https_serve` — `install_host` with stubs: rc 0; the serve call is exactly `timeout 60 tailscale serve --bg --https=443 http://100.100.1.2:30300`, after the deployer-kubeconfig write; the test feeds canary bytes on stdin and the `tailscale` stub asserts it read 0 bytes (proves `</dev/null`); warm-up curl argv has `--resolve demo.example-tailnet.ts.net:443:100.100.1.2`, `https://demo.example-tailnet.ts.net/`, no `-k`/`--insecure`; no call contains `funnel`.
3. `test_install_fails_closed` — parametrized: `CertDomains` null / without the name → rc ≠ 0, message names HTTPS Certificates, no serve call; serve exit 1 / `timeout` exit 124 → rc ≠ 0; serve status with `AllowFunnel {"<name>:443": true}`, Proxy to `:3000`, extra `TCP` port `80`, `HTTPS: false`, extra `Web` host, non-empty `Foreground`, non-empty `Services` → rc ≠ 0; warm-up curl failing 3 times → rc ≠ 0 with 3 tries logged; warm-up failing once then passing → rc 0; valid config → rc 0 (positive control).
4. `test_check_reports_serve_and_funnel` — `check_cluster`: valid config → `PASS: Tailscale Serve is the tailnet-only HTTPS proxy (Funnel off)`; `AllowFunnel` true, `serve status` exit 1, invalid JSON, `tailscale ip -4` exit 1 → the FAIL line is printed (not a silent exit) and rc ≠ 0.
5. `test_browser_check` — `deploy.sh browser-check` with stubs: `200 2 gzip` → two PASS lines, rc 0; `200 1.1 gzip` → HTTPS FAIL; `200 2 ` → gzip FAIL; `502 2 gzip` → both FAIL; curl exit 7 → both FAIL; bad DNSName → both FAIL; each failing case rc ≠ 0; curl argv contains `--http2`, the `--resolve` pair and `https://demo.example-tailnet.ts.net/api/health`, never `-k`/`--insecure`; runs without sudo.
6. `test_install_remote_runs_browser_check` — install-remote rig (`tests/test_demo_host_install_remote.py` harness imported, not edited): `deploy.sh browser-check` is called after `status`; a stand-in failing it (`DEPLOY_FAIL=browser-check`) → row 3 `FAIL (rc 24)`, overall rc ≠ 0; passing → rc 0.
7. `test_tailnet_name_rejects_bad_values` — DNSName `evil;rm -rf /.ts.net.`, `-x.tail.ts.net.`, `demo.ts.net.`, empty, invalid JSON → rc ≠ 0; valid → printed without trailing dot.
8. `test_no_funnel_in_scripts` — case-sensitive regexes `\bfunnel\b` and `--funnel` find nothing in `deploy/demo-host/*.sh` (behavioural partner: test 3 AllowFunnel case).

Named mutants (count==1 replace; listed test must go red):
M-a drop the `GF_SERVER_ENABLE_GZIP` line → 1 · M-b serve target `30300` → `3000` → 2, 3 · M-c drop the CertDomains check → 3 ·
M-d validator ignores `AllowFunnel` → 3, 4 · M-e validator ignores `Foreground` → 3 · M-f browser-check curl adds `-k` → 5 ·
M-g HTTPS line accepts `1.1` → 5 · M-h gzip PASS without `200` → 5 · M-i `install_tailscale_serve` not called → 2 ·
M-j `tailnet_name` drops the regex → 7 · M-k install-remote skips browser-check → 6 · M-l warm-up single try → 3 ·
M-m `check_cluster` Funnel line not counted → 4.

## Gate (worker; Claude reruns outside the sandbox, bash 5 and `/bin/bash` 3.2)

```
python3 -m pytest -q -rs tests/
shellcheck -S warning deploy/demo-host/bootstrap.sh deploy/demo-host/deploy.sh deploy/demo-host/install-remote.sh
bash -n deploy/demo-host/bootstrap.sh deploy/demo-host/deploy.sh deploy/demo-host/install-remote.sh
make lint        # pyflakes 3.2.0; if absent, say so
```

Report gate output, each mutant's result, changed files. Do not commit.

## Acceptance

```yaml
must:
  - id: M1
    text: demo-host Grafana sends gzip-compressed responses
  - id: M2
    text: after the one command, the VM serves Grafana at https://<machine>.<tailnet DNS name>/ to tailnet members with a valid certificate and HTTP/2; bootstrap check reports Serve tailnet-only with Funnel off and deploy.sh browser-check reports HTTPS/HTTP2 and gzip
must_not:
  - id: N1
    text: Grafana or any port becomes reachable from the internet (Funnel, public listener, changed NodePort binding) or a tailnet name, IP or host alias enters the repo
    red_on_prefix: invariant (no Serve on 3a7c723); tests 3 (AllowFunnel, Foreground, extra port), 4, 8, both identifier scans; mutants M-d, M-e
  - id: N2
    text: install carries on with HTTPS half-configured (no certificates, failed or hung serve, wrong target, certificate not ready) or a check reports PASS on HTTP/1.1, missing gzip, a non-200 or an unverified certificate
    red_on_prefix: tests 2-6 red on 3a7c723 (no install step, no check line, no browser-check); mutants M-b, M-c, M-f, M-g, M-h, M-i, M-k, M-l, M-m
  - id: N3
    text: the hub's Grafana changes
    red_on_prefix: invariant; test 1 root-render assertion
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2, N3]
    command: by Claude - env -i HOME PATH(BSD+Homebrew) TMPDIR python3 -m pytest -q -rs tests/ on m4 under bash 5 and /bin/bash 3.2, shellcheck v0.9.0 image, pyflakes 3.2.0; pre-fix red; each named mutant applied (count==1) and its test red
    intent: "Before anything touches the demo host, tests on a laptop show the dashboard will be compressed and served at a secure address on your private network, that the install stops rather than half-setting it up, that the checks pass only for a real secure HTTP/2 connection, and that nothing opens to the internet, no private address is written into the code, and the hub is untouched."
  - id: E2
    kind: live
    by: operator (enables HTTPS Certificates and the 443 grant in the Tailscale admin console, runs the one command, opens the page) and Claude (reads the check output, the host and the public probe, read-only)
    proves: [M1, M2, N1]
    check: operator enables tailnet HTTPS Certificates (accepting that the machine's tailnet name appears in public certificate logs) and adds TCP 443 to the group:operator -> tag:kgi grant; with Tailscale DNS on the Mac (tailscale set --accept-dns=true), runs make demo-host-install HOST=kgi-vm REF=<v0.0.21 head> outside demo hours; summary rows all PASS, phase 2 shows the Serve/Funnel-off PASS line and phase 3 the two browser-check PASS lines; operator opens https://<machine>.<tailnet DNS name>/ in Safari, sees a valid padlock, logs in and loads the dashboard; Claude confirms read-only that tailscale serve status shows no Funnel and that child C's E3 public probe still finds 443 closed on the public address
    intent: "Outside demo time you switch on secure addresses for your private network (this lists the machine's private-network name in public certificate logs, but not a way in) and allow its web port, then run the usual one command; its checks say the dashboard is now secure, compressed and still private, and you open the new https address in Safari, log in and see it load faster; Claude confirms nothing is reachable from the internet."
interface:
  - https://<machine>.<tailnet DNS name>/ (tailnet only); http://<tailnet IP>:30300 unchanged
  - bootstrap check: one new line; deploy.sh browser-check: two lines; install summary row 3 includes browser-check
```

## Review history

- rev 1 (Claude, 2026-12-10).
- rev 2 (Claude, 2026-12-10): Fable and Neon both NEEDS REWORK; all findings verified against code/source and folded in:
  Grafana-response checks moved out of `bootstrap.sh check` (phase 2 runs before deploy) into new `deploy.sh browser-check`
  called by install-remote phase 3; README wording avoids the forbidden suffix; inline-Python rule keeps the identifier
  scan unchanged; real ServeConfig shape (map `AllowFunnel`, `Foreground`, `Services`) in validator and tests; `timeout`
  + closed stdin on serve (P7); certificate warm-up (P8); `set -e` guards; tighter name regex and `grep --`; missing
  `tailscale` stub at `:850`, `:829` dropped; CT-log disclosure and accept-dns in E2; uninstall removes the 443 grant;
  P6 proven from netstack source; exact Funnel regexes for test 8; more mutants.
- rev 3 (Claude, 2026-12-10): Neon round 2 READY WITH FIXES; folded in: the install-remote assertions at `:181`/`:304`
  (scope exception, approved by the operator 2026-12-10); tool checks moved from `preflight` into `install_tailscale_serve`; warm-up prints
  nothing and sleeps between tries; `CertDomains` captured before `grep`; stdin proof in test 2; scan rule covers
  `deploy.sh` and comments; Files line range fixed.
