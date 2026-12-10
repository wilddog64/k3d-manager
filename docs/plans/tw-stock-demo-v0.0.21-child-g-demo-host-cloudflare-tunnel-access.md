# tw-stock-demo v0.0.21 child G — demo-host Grafana through a Cloudflare Tunnel behind Cloudflare Access

**Status:** DRAFT — rev 1, 2026-12-10 (Claude); reviews pending (Fable, Neon); intents pending
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`; builds on children A–F (F's gzip applies here too)
**Approval:** operator 2026-12-10: "so can you spec out the proposal changes and have Fable/Neon review then send me an intents?" (proposal 3 of 3: Cloudflare Tunnel + Access)
**Intent approved:** pending
**Intent approval words:** pending
**Repo / branch:** `tw-stock-demo`, `v0.0.21` (base: child F's landed head)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Risk:** high (publishes a hostname for the customer-facing host; security track: access control is the product)

## Goal

Give the operator's friend (Taiwan) and the operator (US) a normal `https://<hostname>/` link to the demo Grafana,
with no Tailscale install, no inbound port and no public Grafana: Cloudflare Access (email one-time code, two allowed
emails) in front, Grafana's own login behind it. `cloudflared` runs on the VM and dials out to Cloudflare; Cloudflare's
edge (Taipei for the friend, US for the operator) terminates TLS with HTTP/2–3 and caches Grafana's static files.
The later KGI real-time data (two viewers only, per the parent plan) needs exactly this gate.

## Operator decisions (before dispatch)

1. **Hostname** under the operator's Cloudflare zone (e.g. `stockdemo.<zone>`). Lives only in the Cloudflare dashboard,
   never in the repo.
2. **Allowed emails:** the operator's and the friend's (Access policy, dashboard only).
3. **Tunnel type:** remotely managed (token; ingress rule set in the dashboard: hostname →
   `http://grafana.stock-demo.svc.cluster.local:3000`). The token goes into a Kubernetes Secret through a terminal
   prompt on the host (§3); it never passes through Claude, an argument, a file in the repo or a log.

## Context

- Lessons from the hub's own tunnel (memory, 2026-07/09): **two connectors on one tunnel caused intermittent 502s**
  (one stale) — exactly one replica, `Recreate`; Cloudflare answers **403 `error code: 1010` to probes without a
  User-Agent** — live probes send one.
- Demo host platform objects are applied by `bootstrap.sh` (`write_platform`, admin kubeconfig); the `deployer`
  ServiceAccount is namespace-scoped to `stock-demo`, so a new namespace belongs in the platform layer.
- `stock-demo` has no NetworkPolicy; `kgi-collector` is default-deny + DNS (`platform/kgi-collector-netpol.yaml`).
- AppArmor: demo-host pods run under the pinned `stock-demo-default` Localhost profile (child D; host-global profile).
- Public probe (`install-remote.sh:112`) must keep finding every listed port closed: `cloudflared` opens none.

## Proofs (external behaviour, before dispatch)

| # | Claim | Proof |
|---|---|---|
| P1 | Image pin | `cloudflare/cloudflared:2026.12.0` (latest release, 2026-12-03), index digest `sha256:cfe98613e211b393c5dd7dfd7adc4d302a16d87d7601b5f193edf343cc1e0254` (linux/amd64 + arm64), `docker buildx imagetools inspect`, m4, 2026-12-10 |
| P2 | **Pending (before dispatch, Claude, offline):** `cloudflared tunnel run` reads the token from env `TUNNEL_TOKEN`, `--no-autoupdate` and `--metrics <addr>` exist, `/ready` returns 200 only with a live connection, and the image runs as non-root with a read-only root filesystem | cloudflared source at tag `2026.12.0` (`cmd/cloudflared/tunnel/cmd.go` flags, `metrics` ready handler) + `docker run --read-only --user 65532` of the pinned image showing `--help` and `/ready` 503 without a token |
| P3 | **Pending (live, E2):** an Access-protected hostname answers an unauthenticated request with a redirect to `<team>.cloudflareaccess.com`, never the origin | E2 probe |

## Change

### §1 Platform — new `deploy/demo-host/platform/edge.yaml` (applied by `write_platform`)

- Namespace `demo-edge`, `pod-security.kubernetes.io/enforce: restricted`.
- NetworkPolicy `default-deny` (Ingress + Egress), `allow-dns` (as kgi-collector), `allow-egress-cloudflare`
  (TCP 7844 and TCP 443 to `0.0.0.0/0` except `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`, `100.64.0.0/10`),
  `allow-egress-grafana` (TCP 3000 to pods `app: grafana` in namespace `stock-demo`).
- Deployment `cloudflared`: `replicas: 1`, `strategy: Recreate`, `automountServiceAccountToken: false`; image P1;
  args `[tunnel, --no-autoupdate, --metrics, 0.0.0.0:2000, run]`; env `TUNNEL_TOKEN` from Secret `cloudflared-token`
  key `token`; pod and container securityContext restricted (runAsNonRoot, uid 65532, readOnlyRootFilesystem, drop ALL,
  seccomp RuntimeDefault) plus pod-level `appArmorProfile: {type: Localhost, localhostProfile: stock-demo-default}`;
  readiness `httpGet /ready :2000`; resources requests 20m/32Mi, limits 200m/128Mi. No Service, no hostNetwork, no hostPort.

### §2 `write_platform` applies `edge.yaml` after `namespaces.yaml`.

### §3 Token — new `bootstrap.sh tunnel-token` subcommand (sudo, terminal only)

Refuses without a terminal; reads the token with `read -rs` (no echo); validates it is non-empty and matches
`^[A-Za-z0-9_=-]{40,}$`; pipes it on stdin to `kubectl --kubeconfig "$ADMIN_KUBECONFIG" -n demo-edge create secret
generic cloudflared-token --from-file=token=/dev/stdin --dry-run=client -o yaml | kubectl … apply -f -`; never echoes,
logs or passes it as an argument; restarts the Deployment. `install` does not prompt for it (the tunnel is optional
until the operator runs `tunnel-token`).

### §4 Check — `check_cluster`

- `PASS|FAIL: cloudflared single connector ready` when the Secret exists: Deployment `demo-edge/cloudflared`
  `spec.replicas == 1`, `status.readyReplicas == 1`, exactly one pod. When the Secret is absent: `SKIP: cloudflared
  (no tunnel token)` — not counted as PASS or FAIL.
- `PASS|FAIL: demo-edge denies other egress` — a restricted probe pod in `demo-edge` (labelled so only DNS applies)
  cannot reach `1.1.1.1:80` (as the kgi-collector egress check); positive control: same pod resolves DNS.

### §5 README + CHANGELOG

README `## Public link (Cloudflare)`: create the tunnel (remotely managed) and copy its token; run `sudo bash
deploy/demo-host/bootstrap.sh tunnel-token` in a terminal and paste it; set the public hostname route to
`http://grafana.stock-demo.svc.cluster.local:3000`; create an Access application for the hostname with an Allow policy
listing exactly the two emails (no "everyone", no bypass); keep Grafana's login. Uninstall: delete the Access
application and tunnel in the dashboard, `kubectl delete ns demo-edge`. CHANGELOG one line.

## What NOT to do

- No Access bypass, no "Everyone"/domain-wide policy text in docs, no Grafana anonymous access, no second replica,
  no Service/hostNetwork/hostPort/ingress object for `demo-edge`, no change to k3s, ufw, the NodePort or the public probe.
- The token never appears in an argument, environment file, repo file, test fixture value that looks real, or output.
- No hostname, team domain, account ID or email in the repo.
- Existing-test edits: stub-only (listed below); no assertion changes. No memory-bank, PR, hook skipping.

## Files

| File | Change |
|---|---|
| `deploy/demo-host/platform/edge.yaml` | new §1 |
| `deploy/demo-host/bootstrap.sh` | §2, §3, §4 |
| `deploy/demo-host/README.md`, `CHANGELOG.md` | §5 |
| `tests/test_demo_host_edge.py` | new (tests below) |
| `tests/test_demo_host.py`, `tests/test_demo_host_apparmor.py`, `tests/test_demo_host_https.py` | stub-only edits where `install_host`/`check_cluster` run: kubectl stubs answer the new `demo-edge` reads (Secret absent → SKIP path). No assertion changes |

## Contract readers

- **Secret `demo-edge/cloudflared-token` key `token`:** writer `bootstrap.sh tunnel-token`; reader the cloudflared pod env; `check_cluster` reads existence only (`get secret -o name`), never the value.
- **Namespace `demo-edge` and its NetworkPolicies:** writer `write_platform`; readers kube-apiserver/CNI; `check_cluster`.
- **Grafana Service `stock-demo/grafana:3000`:** new reader cloudflared (cluster DNS). Unchanged.
- **Cloudflare dashboard objects (tunnel route, Access app/policy):** operator-owned, outside the repo; E2 proves them.

## New tests (`tests/test_demo_host_edge.py`)

1. `test_edge_manifest_locked_down` — parse `edge.yaml`: namespace restricted; one Deployment, `replicas: 1`, `Recreate`, pinned image digest P1, args exact, token only via `secretKeyRef`, securityContext fields exact, Localhost AppArmor profile, readiness `/ready:2000`; no Service/Ingress/hostNetwork/hostPort/hostPath; NetworkPolicies exactly the four, egress excludes private and tailnet ranges.
2. `test_write_platform_applies_edge` — stub kubectl: `write_platform` applies `namespaces.yaml` then `edge.yaml`.
3. `test_tunnel_token_never_leaks` — run `tunnel-token` with a pty-less stdin → refuses; with a pseudo-terminal (python `pty`) and canary token `CANARY-TOKEN-` + 40 chars: kubectl stub receives it **only on stdin**; argv of every call, stdout, stderr and `CALL_LOG` never contain the canary; invalid tokens (empty, `a b`, `x;y`) refused before kubectl runs.
4. `test_check_edge_lines` — stubs: Secret absent → `SKIP: cloudflared (no tunnel token)` and rc unaffected; Secret present + ready 1/1 → PASS; readyReplicas 0, replicas 2, or two pods → FAIL and rc ≠ 0; egress probe open → FAIL; DNS control failing → FAIL.
5. `test_no_identifiers_or_bypass_text` — repo scan: no `cloudflareaccess.com` team names, no `bypass`/`everyone` policy text in README, no token-shaped strings.

Named mutants: M-a `replicas: 2`; M-b `RollingUpdate`; M-c token passed as `--token "$token"` arg; M-d `read -r` (echo on);
M-e check counts replicas 2 as PASS; M-f egress policy drops the private-range `except`; M-g SKIP counted as PASS;
M-h drop the AppArmor profile — each with its catching test named by the worker in the report and verified by Claude.

## Gate

As child F (`pytest -q -rs tests/`, shellcheck, `bash -n`, `make lint`).

## Acceptance

```yaml
must:
  - id: M1
    text: the operator and one named friend open https://<hostname>/ in any browser, sign in to Cloudflare Access with an emailed one-time code, then see the Grafana login and the demo dashboards
  - id: M2
    text: cloudflared runs as one locked-down connector that dials out only to Cloudflare and Grafana, and bootstrap check reports it ready (or skipped when no token is set)
must_not:
  - id: N1
    text: anyone not on the Access list reaches Grafana (no bypass, no direct origin, no anonymous Grafana), or the VM opens an inbound port
    red_on_prefix: invariant; tests 1, 5; live E2 unauthenticated probe; mutant M-f
  - id: N2
    text: the tunnel token appears in an argument, output, log, repo file or Claude's context
    red_on_prefix: test 3 with canary; mutants M-c, M-d
  - id: N3
    text: two connectors run on the tunnel, or check reports PASS for a missing/duplicated connector
    red_on_prefix: tests 1, 4; mutants M-a, M-b, M-e, M-g
evidence:
  - id: E1
    kind: offline
    proves: [M2, N1, N2, N3]
    command: by Claude - env -i pytest -q -rs tests/ on m4 (bash 3.2), shellcheck v0.9.0, pyflakes 3.2.0; pre-fix red; named mutants applied (count==1) and red; P2 proof captured before dispatch
    intent: "Before anything touches the demo host, tests on a laptop show the new connector is a single locked-down program that can only talk to Cloudflare and the dashboard, that the secret key you paste can never show up on screen, in logs or anywhere else, and that the checks catch a missing or doubled connector."
  - id: E2
    kind: live
    by: operator (creates tunnel, route and Access app in the Cloudflare dashboard; pastes the token into the host prompt; runs install; signs in) and Claude (read-only probes, no credentials)
    proves: [M1, M2, N1]
    check: operator sets up the tunnel and Access (two emails), runs `sudo bash deploy/demo-host/bootstrap.sh tunnel-token` in a terminal on the host and the one command; check shows cloudflared PASS; Claude, from m4 with a User-Agent, finds https://<hostname>/ answers unauthenticated requests with a redirect to the Access login and never Grafana content; child C E3 public probe still finds every listed port closed; operator signs in with the emailed code and sees the Grafana login, then the dashboard; the friend does the same from Taiwan
    intent: "You create the link and the two-person guest list in Cloudflare, paste the connection key into the demo host yourself, and run the usual install; Claude checks that a stranger opening the link only ever sees Cloudflare's sign-in page and that no port on the VM opened; then you and your friend each sign in with a code sent to your email and see the dashboard."
interface:
  - https://<hostname>/ (Cloudflare Access, then Grafana login)
  - sudo bash deploy/demo-host/bootstrap.sh tunnel-token (terminal only)
  - bootstrap check: cloudflared single connector ready | SKIP; demo-edge denies other egress
```

## Review history

- rev 1 (Claude, 2026-12-10): blind reviews by Fable and Neon pending. P2 proof owed before dispatch.
