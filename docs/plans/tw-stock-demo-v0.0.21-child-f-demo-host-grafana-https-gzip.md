# tw-stock-demo v0.0.21 child F — demo-host Grafana over tailnet HTTPS (HTTP/2) with gzip

**Status:** DRAFT — rev 1, 2026-12-10 (Claude); reviews pending (Fable, Neon); intents pending
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`; builds on children A (bootstrap), C (one-command install), D (AppArmor), E (KUBECONFIG export)
**Approval:** operator 2026-12-10: "the browser is a common for human to view and see what happen. so can you spec out the proposal changes and have Fable/Neon review then send me an intents?"
**Intent approved:** pending
**Intent approval words:** pending
**Repo / branch:** `tw-stock-demo`, `v0.0.21` (base `3a7c723`)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Risk:** medium (adds a tailnet listener on the customer-facing host; Grafana config change)

## Goal

The operator watches the demo in a browser from the US; the VM is in Taiwan (164 ms round trip, direct Tailscale path,
VM idle — measured 2026-12-10). Grafana sends every response uncompressed over plain HTTP/1.1, so each page pays many
long round trips at full size. Make the browser path fast enough to use for demos and live checks:

1. **gzip:** Grafana compresses responses.
2. **HTTPS + HTTP/2 on the tailnet:** Tailscale Serve terminates TLS with the tailnet certificate and proxies to the
   Grafana NodePort, so the browser gets `https://<vm>.<tailnet>.ts.net/` with HTTP/2 (all requests on one connection).

Nothing becomes public: Serve is tailnet-only and Funnel stays off. The existing `http://<tailnet IP>:30300` path stays.

## Context (tw-stock-demo `v0.0.21` @ `3a7c723`)

- `deploy/demo-host/app/grafana.yaml:36-46` — Grafana env (no `GF_SERVER_ENABLE_GZIP`); Service NodePort 30300 (`:80-87`). Demo-host only: the hub renders the root kustomization and never this file.
- `deploy/demo-host/k3s-config.yaml` — `kube-proxy-arg: ["nodeport-addresses=TS_IP/32"]`: the NodePort answers only on the VM's tailnet IPv4 (confirmed live 2026-12-10: `127.0.0.1:30300` and the LAN address refuse, tailnet IP answers 200).
- `deploy/demo-host/bootstrap.sh` — `preflight` (`:66-84`) sets and validates `TS_IP` from `tailscale ip -4`; `install_host` (`:208-223`); `check_cluster` (`:225-336`, does not call `preflight`, so it has no `TS_IP`); dispatcher `:337-344`.
- `deploy/demo-host/README.md:20-25` — tailnet policy grants `group:operator` → `tag:kgi` on TCP 30300 only.
- `deploy/demo-host/install-remote.sh:112` — public probe expects ports 22 80 443 3000 5432 6443 10250 30300 closed on the public address; unaffected (Serve listens on the tailnet only).
- Demo host: Tailscale 1.106.4; tailnet HTTPS certificates **not enabled** (`tailscale status --json` → `CertDomains: null`); no Serve config (read-only, 2026-12-10).

## Proofs (external behaviour, before dispatch)

| # | Claim | Proof |
|---|---|---|
| P1 | `GF_SERVER_ENABLE_GZIP=true` makes the pinned Grafana gzip HTML, JS and API responses | m4, 2026-12-10T02:24Z, `grafana/grafana:12.4.15@sha256:2894082f…` in docker: `false` → login 47157 B, no `content-encoding`; `true` → login 10294 B `gzip`, JS 31816 B `gzip`, `/api/health` `gzip` |
| P2 | Serve's HTTPS listener negotiates HTTP/2 | tailscale `v1.106.4` source: `ipn/ipnlocal/cert.go:165` `serveTLSNextProtos()` returns `{"h2", "http/1.1"}`, used by `serve.go:682` for HTTPS Serve |
| P3 | Serve may proxy to a non-localhost IP target | `ipn/serve.go:764-820` `ExpandProxyTargetValue`: a valid IP host is accepted (port required only for localhost) |
| P4 | Serve's proxy keeps the browser's Host header (Grafana's CSRF origin check sees a matching host; no `root_url` needed) | `ipn/ipnlocal/serve.go:1014-1019`: `r.Out.Host = r.In.Host` for non-socket targets; sets `X-Forwarded-Host/Proto/For` (`:1160-1165`) |
| P5 | CLI form | `cmd/tailscale/cli/serve_v2.go:241-243`: `--bg`, `--https=<port>`; target as URL |
| P6 | **Pending, live (E2):** Serve on Linux with kernel TUN accepts tailnet connections on 443 while ufw is active (Serve intercepts in tailscaled before the kernel), and the tailnet policy needs a TCP 443 grant | E2 runs it; a failure sends this back |

## Change

### §1 gzip — `deploy/demo-host/app/grafana.yaml`

Add after `GF_LOG_MODE` (`:38`): `- {name: GF_SERVER_ENABLE_GZIP, value: "true"}`. No other env change.

### §2 bootstrap — `deploy/demo-host/bootstrap.sh`

New helper and step (bash 3.2 compatible, `python3` for JSON — present on Ubuntu; `preflight` gains `command -v python3 >/dev/null || fail 'python3 is required'`):

```bash
tailnet_name() {
  local name
  name=$(tailscale status --json --peers=false | python3 -c 'import json,sys; print(json.load(sys.stdin)["Self"]["DNSName"].rstrip("."))') || return 1
  [[ $name =~ ^[a-z0-9-]+\.[a-z0-9-]+\.ts\.net$ ]] || return 1
  printf '%s\n' "$name"
}
install_tailscale_serve() {
  local name certs status
  name=$(tailnet_name) || fail 'cannot read the tailnet name'
  certs=$(tailscale status --json --peers=false | python3 -c 'import json,sys; print("\n".join(json.load(sys.stdin).get("CertDomains") or []))')
  grep -Fxq "$name" <<< "$certs" || fail 'HTTPS certificates are not enabled for this tailnet (admin console: DNS, HTTPS Certificates)'
  tailscale serve --bg --https=443 "http://$TS_IP:30300" || fail 'tailscale serve failed'
  status=$(tailscale serve status --json) || fail 'cannot read tailscale serve status'
  python3 -c '<validator>' "$name" "$TS_IP" <<< "$status" || fail 'tailscale serve config is not the expected tailnet-only HTTPS proxy'
}
```

The validator (inline Python, exact text is the worker's) exits 0 only when: `TCP["443"]["HTTPS"]` is true;
`Web["<name>:443"]["Handlers"]["/"]["Proxy"] == "http://<TS_IP>:30300"`; `AllowFunnel` is absent or has no true value;
no other TCP port is configured. `install_host` calls `install_tailscale_serve` last (after `write_deployer_kubeconfig`).
No `funnel` subcommand or `--funnel`/`AllowFunnel: true` anywhere in the repo's scripts.

### §3 check — `check_cluster`

Before the namespace loop, three lines (each FAIL increments `failures`):

- `PASS|FAIL: Tailscale Funnel off` — `tailscale serve status --json` parsed; FAIL if any `AllowFunnel` value is true or the read fails.
- `PASS|FAIL: grafana HTTPS over tailnet (HTTP/2)` and `PASS|FAIL: grafana responses gzip-compressed` — one request:
  `ip=$(tailscale ip -4)`, `name=$(tailnet_name)`, then
  `curl -sS --max-time 10 --http2 --resolve "$name:443:$ip" -H 'Accept-Encoding: gzip' -o /dev/null -w '%{http_code} %{http_version} %header{content-encoding}' "https://$name/api/health"`;
  HTTPS line PASS iff output starts `200 2`; gzip line PASS iff the third field is `gzip`. TLS verification on (no `-k`/`--insecure`);
  `--resolve` so the check does not depend on the VM's DNS settings.

### §4 README — `deploy/demo-host/README.md`

- Prerequisite: enable **HTTPS Certificates** in the Tailscale admin console (DNS page). Note: certificate issuance
  publishes the machine's `*.ts.net` name in public Certificate Transparency logs (name only; no reachability: the
  listener is tailnet-only).
- Tailnet policy: add TCP 443 to the existing `group:operator` → `tag:kgi` grant.
- Browser URL `https://<vm>.<tailnet>.ts.net/` (the operator's Mac needs Tailscale DNS on: `tailscale set --accept-dns=true`).
- Uninstall: add `tailscale serve --https=443 off`.

### §5 CHANGELOG — one line under `## v0.0.21 (unreleased)`

"Serve demo-host Grafana over tailnet HTTPS (HTTP/2) with gzip."

## What NOT to do

- No Funnel, no public listener, no change to k3s `nodeport-addresses`, the NodePort, ufw rules or the public probe list.
- No `GF_SERVER_ROOT_URL`/`GF_SERVER_DOMAIN` (P4 keeps Host; a tailnet name must never enter the repo).
- Do not change `kgi-collector`, AppArmor, the deploy path or `install-remote.sh`.
- Do not change or remove an assertion in an existing test; existing-test edits are limited to the stub/env edits listed below.
- Do not update `memory-bank/`, create a PR, skip hooks, or touch files outside ## Files.

## Files

| File | Change |
|---|---|
| `deploy/demo-host/app/grafana.yaml` | §1 |
| `deploy/demo-host/bootstrap.sh` | §2, §3 |
| `deploy/demo-host/README.md` | §4 |
| `CHANGELOG.md` | §5 |
| `tests/test_demo_host_https.py` | new (tests below) |
| `tests/test_demo_host.py` | stub-only edits: `:799` and `:829` `tailscale` stubs answer `status --json --peers=false` (JSON with `Self.DNSName` `demo.example-tailnet.ts.net.` and `CertDomains`), `serve --bg …` (exit 0, logged), `serve status --json` (valid tailnet-only config); `:850` test gets a `curl` stub answering `200 2 gzip`. No assertion changes |
| `tests/test_demo_host_apparmor.py` | stub-only edits: the install-path command strings at `:99`, `:112` add `install_tailscale_serve() { :; };`; the `check_cluster` test (`:120-143`) gets `tailscale` and `curl` stubs answering as above. No assertion changes |

Any other existing test that needs a change: stop and report (frozen-spec rule).

## Contract readers

- **TCP 443 on the VM's tailnet address (new listener, writer `install_tailscale_serve`):** readers — the operator's browser; `check_cluster` (§3); the tailnet policy (README §4, admin console). Public probe (`install-remote.sh:112`) checks the *public* address: unchanged and must stay closed.
- **Grafana env `GF_SERVER_ENABLE_GZIP` (writer `grafana.yaml`):** readers — Grafana only; the demo-host overlay is the only renderer (root kustomization does not include `deploy/demo-host/app/grafana.yaml`, test asserts).
- **Bootstrap check output lines** (three new): read by the operator; `install-remote.sh` reads only the exit status.
- **Tailscale state (Serve config) on the host:** written by `install_tailscale_serve`; removed by the README uninstall step.

## New tests (`tests/test_demo_host_https.py`)

Stub `tailscale`, `curl`, `python3` is real. Fixtures use `demo.example-tailnet.ts.net` and `100.100.1.2` (no real identifiers; host-identifier scan stays green).

1. `test_grafana_gzip_enabled_on_demo_host_only` — overlay render: grafana container env has `GF_SERVER_ENABLE_GZIP=true` exactly once; root (hub) render contains no `GF_SERVER_ENABLE_GZIP`.
2. `test_install_configures_tailnet_https_serve` — run `install_host` with the existing stubs plus stub `tailscale` (logs argv); rc 0; the serve call is exactly `serve --bg --https=443 http://100.100.1.2:30300` and comes after the `write_deployer_kubeconfig` work; no call contains `funnel`.
3. `test_install_fails_closed_without_certs_or_with_bad_serve` — parametrized: `CertDomains` null / not containing the name → rc ≠ 0, message names HTTPS Certificates, **no** `serve --bg` call; `serve` exit 1 → rc ≠ 0; serve status with `AllowFunnel: true`, with proxy to another target, with an extra TCP port, or with `HTTPS: false` → rc ≠ 0; `ok` → rc 0 (positive control).
4. `test_check_reports_https_http2_gzip_and_funnel` — `check_cluster` with stubs: PASS on `200 2 gzip` + Funnel off (rc 0); FAIL lines and rc ≠ 0 for `200 1.1 gzip`, `200 2 ` (no gzip), `502 2 gzip`, curl failure, Funnel on; curl argv contains `--resolve demo.example-tailnet.ts.net:443:100.100.1.2` and `https://demo.example-tailnet.ts.net/api/health` and never `-k`/`--insecure`.
5. `test_no_funnel_in_scripts` — no `funnel` token in `deploy/demo-host/*.sh` (static guard; paired with test 3's AllowFunnel case as the behavioural check).
6. `test_tailnet_name_rejects_bad_values` — `tailnet_name` with DNSName `evil;rm -rf /.ts.net.`, `demo.ts.net.`, empty, invalid JSON → rc ≠ 0; valid → prints without trailing dot.

Named mutants (count==1 replace; the named test must go red):
- M-a: drop `GF_SERVER_ENABLE_GZIP` line → test 1. M-b: serve target `30300` → `3000` → tests 2, 3(ok-validator).
- M-c: drop the CertDomains check → test 3. M-d: validator ignores `AllowFunnel` → test 3. M-e: curl adds `-k` → test 4.
- M-f: HTTPS line accepts `1.1` → test 4. M-g: gzip FAIL not counted → test 4. M-h: `install_tailscale_serve` not called → test 2.
- M-i: `tailnet_name` drops the regex → test 6.

## Gate (worker; Claude reruns outside the sandbox, both shells)

```
python3 -m pytest -q -rs tests/
shellcheck -S warning deploy/demo-host/bootstrap.sh
bash -n deploy/demo-host/bootstrap.sh
make lint        # pyflakes 3.2.0; if absent, say so
```

Report gate output, each mutant's result, changed files. Do not commit.

## Acceptance

```yaml
must:
  - id: M1
    text: demo-host Grafana sends gzip-compressed responses
  - id: M2
    text: after bootstrap install, the VM serves Grafana at https://<vm>.<tailnet>.ts.net/ to tailnet members with a valid certificate and HTTP/2, and bootstrap check reports HTTPS, HTTP/2, gzip and Funnel off
must_not:
  - id: N1
    text: Grafana or any port becomes reachable from the internet (Funnel, public listener, changed NodePort binding) or a tailnet name enters the repo
    red_on_prefix: invariant (no Serve on 3a7c723); tests 3 (AllowFunnel, extra port), 5, host-identifier scan; mutant M-d
  - id: N2
    text: install carries on with HTTPS half-configured (no certificates, failed serve, wrong target) or check reports PASS on HTTP/1.1, missing gzip or an unverified certificate
    red_on_prefix: tests 2-4 red on 3a7c723 (no install step, no check lines); mutants M-b, M-c, M-e, M-f, M-g, M-h
  - id: N3
    text: the hub's Grafana changes
    red_on_prefix: invariant; test 1 root-render assertion
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2, N3]
    command: by Claude - env -i HOME PATH(BSD+Homebrew) TMPDIR python3 -m pytest -q -rs tests/ on m4 (bootstrap runs under /bin/bash 3.2), shellcheck v0.9.0 image, pyflakes 3.2.0; pre-fix red; each named mutant applied (count==1) and its test red
    intent: "Before anything touches the demo host, tests on a laptop show the dashboard will be compressed and served over the private network's secure address, that the install stops instead of half-setting it up, that the checks only pass for a real secure fast connection, and that nothing is opened to the internet or changes the hub."
  - id: E2
    kind: live
    by: operator (enables HTTPS Certificates and the 443 grant in the Tailscale admin console, runs the one command) and Claude (reads the check, the host and the public probe, read-only)
    proves: [M1, M2, N1]
    check: operator enables tailnet HTTPS Certificates and adds TCP 443 to the group:operator -> tag:kgi grant; then make demo-host-install HOST=kgi-vm REF=<v0.0.21 head> outside demo hours; check shows the three new PASS lines; operator opens https://<vm>.<tailnet>.ts.net/ in Safari and logs in (padlock valid); Claude confirms from the host curl reports HTTP/2 + gzip, tailscale serve status shows no Funnel, and child C's E3 public probe still finds 443 closed on the public address
    intent: "Outside demo time you switch on secure addresses for your private network and allow its web port, then run the usual one command; the install's checks say the dashboard is now secure, fast and still private, and you open the new https address in Safari and log in to see it load quicker; Claude confirms nothing is reachable from the internet."
interface:
  - https://<vm>.<tailnet>.ts.net/ (tailnet only); http://<tailnet IP>:30300 unchanged
  - bootstrap check prints three new lines
```

## Review history

- rev 1 (Claude, 2026-12-10): blind reviews by Fable and Neon pending.
