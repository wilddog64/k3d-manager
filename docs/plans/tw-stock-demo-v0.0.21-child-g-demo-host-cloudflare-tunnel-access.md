# tw-stock-demo v0.0.21 child G — demo-host Grafana through a Cloudflare Tunnel behind Cloudflare Access

**Status:** LANDED — tw-stock-demo@a6c04fda (auto: land 2026-12-09; verify pending); rev 4, 2026-12-10 (Claude); Fable + Neon blind reviews folded in; intents pending
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`; builds on children A–F (F's gzip applies here too)
**Approval:** operator 2026-12-10: "so can you spec out the proposal changes and have Fable/Neon review then send me an intents?" (proposal: Cloudflare Tunnel + Access for the friend's browser)
**Scope exception (approved, operator 2026-12-10: "updating test_demo_host_install_remote.py, and replace two approved test range approved"; replaces the two-range exception approved earlier the same day with "all approved"):** add exactly Cloudflare's 15 published IPv4 ranges (P9) to `allowed_ips` in `tests/test_demo_host.py:932` — the identifier scan otherwise refuses the egress policy. No other assertion change.
**Intent approved:** operator, 2026-12-10
**Intent approval words:** "all approved" (operator, 2026-12-10, answering: approve E1/E2 for child F, E1/E2 for child G, and the two Cloudflare ranges in the identifier-scan test); reconfirmed for rev 4 wording (E1 "can only talk to Cloudflare and the dashboard"): "intents approved" (operator, 2026-12-10)
**Repo / branch:** `tw-stock-demo`, `v0.0.21` (base: child F's landed head)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Risk:** high (publishes a hostname for the customer-facing host; security track: the access gate is the product)

## Goal

Give the operator's friend (Taiwan) and the operator (US) a normal `https://<hostname>/` link to the demo Grafana, with
no Tailscale install, no inbound port and no public Grafana: Cloudflare Access (emailed one-time code, exactly two
allowed emails) in front, Grafana's own login behind it. `cloudflared` on the VM dials out to Cloudflare; Cloudflare's
nearest edge terminates TLS (HTTP/2–3). The later KGI real-time data (two viewers only) needs exactly this gate.

## Operator decisions (before E2, not before dispatch)

1. **Hostname** under the operator's Cloudflare zone — dashboard only, never in the repo.
2. **Allowed emails:** the operator's and the friend's — Access policy, dashboard only.
3. **Tunnel type:** remotely managed (token; route set in the dashboard to
   `http://grafana.stock-demo.svc.cluster.local:3000`). The token is pasted by the operator into a terminal prompt on the
   host (§4); it never passes through Claude, an argument, an environment variable, the repo or a log.

## Context

- Hub tunnel lessons (memory): **two connectors on one tunnel gave intermittent 502s** → one replica, `Recreate`;
  Cloudflare answers **403 `error code: 1010` to requests without a User-Agent** → live probes send one.
- `bootstrap.sh` `write_platform` (`:85`) applies platform manifests with the admin kubeconfig; the deployer
  ServiceAccount is limited to `stock-demo`, so the new namespace is platform-layer.
- `platform/kgi-collector-netpol.yaml` — the default-deny + DNS pattern to copy; `check_cluster` already runs an egress
  probe pod for `kgi-collector` and cleans up via its probe-pod list.
- Child D: demo-host pods use the pinned `stock-demo-default` Localhost AppArmor profile.
- `install-remote.sh:112` public probe must keep finding every listed port closed: cloudflared opens none.
- Identifier scan `tests/test_demo_host.py:931-941` covers every file under `deploy/demo-host/`: IPs only from
  `allowed_ips`; dotted words only from `allowed_hosts` or `*.svc.cluster.local`. Hence `--metrics :2000` (no `0.0.0.0`),
  no `cloudflareaccess.com`/`argotunnel.com` literals in repo files, and the scope exception above for Cloudflare's published ranges.

## Proofs (external behaviour)

| # | Claim | Proof |
|---|---|---|
| P1 | Image pin | `cloudflare/cloudflared:2026.12.0` (latest, 2026-12-03), index digest `sha256:cfe98613e211b393c5dd7dfd7adc4d302a16d87d7601b5f193edf343cc1e0254` (amd64 + arm64), m4 2026-12-10 |
| P2 | Pinned image runs non-root (65532) on a read-only root filesystem with all capabilities dropped; reads the token from `TUNNEL_TOKEN_FILE`; accepts `--no-autoupdate --metrics :2000 --protocol http2`; never logs the token | m4, 2026-12-10T02:40Z, `docker run --network <internal> --read-only --user 65532:65532 --cap-drop ALL --security-opt no-new-privileges -e TUNNEL_TOKEN_FILE=… -v token:ro`, dummy base64-JSON token with `CANARY` values: log `Settings: map[metrics::2000 no-autoupdate:true protocol:http2]`, `Environmental variables map[TUNNEL_TOKEN_FILE:/etc/cloudflared/token]`, `Starting tunnel tunnelID=<from token>`; 43 log lines, 0 `CANARY`, 0 token matches. Source: `subcommands.go:43,129-135,149` (token, token-file, transport env) |
| P3 | **With no reachable edge, cloudflared exits (rc 1) instead of waiting unready** → CrashLoopBackOff, not "Running 0/1" | same run: edge discovery DNS failed, container exited 1 within 12 s |
| P4 | `/ready` is 200 only with ≥1 live edge connection, else 503 | `metrics/readiness.go:52-60`, `metrics/metrics.go:80` at `2026.12.0` (Fable) |
| P5 | Token alphabet: standard base64 (`+`, `/` occur) | `management/token.go:104` `base64.StdEncoding`; ASCII JSON yields `+`/`/` (e.g. `"~~~"` → `fn5+`, `"?>"` → `Pz4=`) — Fable's contrary claim was wrong, Neon right |
| P6 | Edges: `_v2-origintunneld._tcp.argotunnel.com` SRV → `region1/region2.v2.argotunnel.com:7844`, A records in `198.41.192.0/24` and `198.41.200.0/24` | `dig`, m4, 2026-12-10 |
| P7 | Default transport is QUIC (UDP 7844) with fallback | `connection/protocol.go:133` (Fable) → pin `--protocol http2` so TCP 7844 suffices |
| P9 | "Protect with Access" makes cloudflared fetch the Access signing keys over HTTPS from `https://<team>.cloudflareaccess.com/cdn-cgi/access/certs`; that name resolves into Cloudflare's published ranges; the tunnel edges (P6) sit inside `198.41.128.0/17` | `ingress/middleware/jwtvalidator.go:18-43` @ `2026.12.0`; `https://www.cloudflare.com/ips-v4` (15 ranges: 173.245.48.0/20, 103.21.244.0/22, 103.22.200.0/22, 103.31.4.0/22, 141.101.64.0/18, 108.162.192.0/18, 190.93.240.0/20, 188.114.96.0/20, 197.234.240.0/22, 198.41.128.0/17, 162.158.0.0/15, 104.16.0.0/13, 104.24.0.0/14, 172.64.0.0/13, 131.0.72.0/22), `dig cloudflareaccess.com` → `104.19.194.29`, `104.19.195.29` (in `104.16.0.0/13`), m4 2026-12-10. Operator chose option A (allow) over dropping origin validation |
| P8 | **Pending, live (E2):** an Access-protected hostname answers unauthenticated requests (any path) with a redirect to the team's Access login, never origin content; with "Protect with Access" on the route, cloudflared rejects requests lacking a valid Access JWT | E2 probes |

## Change

### §1 Platform — new `deploy/demo-host/platform/edge.yaml` (applied by `write_platform` after `namespaces.yaml`)

Document 0 is the Namespace (asserted). Contents:

- Namespace `demo-edge`, `pod-security.kubernetes.io/enforce: restricted`.
- NetworkPolicy `default-deny` (`podSelector: {}`, Ingress + Egress, no rules).
- NetworkPolicy `allow-dns` — as `kgi-collector-netpol.yaml`.
- NetworkPolicy `allow-egress-cloudflare` — `podSelector: {matchLabels: {app: cloudflared}}`; egress TCP 7844 and
  TCP 443 to `ipBlock` entries for exactly Cloudflare's 15 published IPv4 ranges (P9) and nothing else.
- NetworkPolicy `allow-egress-grafana` — `podSelector: {matchLabels: {app: cloudflared}}`; egress TCP 3000 to **one**
  `to` entry combining `namespaceSelector: {matchLabels: {kubernetes.io/metadata.name: stock-demo}}` and
  `podSelector: {matchLabels: {app: grafana}}` (AND, not two OR entries).

### §2 Connector — new `deploy/demo-host/platform/edge-cloudflared.yaml` (applied only when the token Secret exists)

Deployment `demo-edge/cloudflared`: label `app: cloudflared`; `replicas: 1`; `strategy: {type: Recreate}`;
`automountServiceAccountToken: false`; image P1; args
`[tunnel, --no-autoupdate, --metrics, ":2000", --protocol, http2, run]`; env `TUNNEL_TOKEN_FILE=/etc/cloudflared/token`;
volume from Secret `cloudflared-token` (`defaultMode: 0440`) mounted read-only at `/etc/cloudflared`; pod
securityContext `runAsNonRoot: true`, `runAsUser: 65532`, `runAsGroup: 65532`, `fsGroup: 65532`,
`seccompProfile: RuntimeDefault`, `appArmorProfile: {type: Localhost, localhostProfile: stock-demo-default}`; container
`allowPrivilegeEscalation: false`, `readOnlyRootFilesystem: true`, `capabilities: {drop: [ALL]}`; readiness
`httpGet /ready :2000`; resources requests 20m/32Mi, limits 200m/128Mi. No Service, Ingress, host networking, host
ports or host paths (do not write those field names at all, even as `false`).

Applying it only when the Secret exists keeps a fresh install free of a pod stuck in `CreateContainerConfigError`
(Fable SHOULD FIX 6).

### §3 `install_host` / `write_platform`

`write_platform` applies `edge.yaml` after `namespaces.yaml`. After it, `write_platform` then checks the Secret
(`kubectl --kubeconfig "$ADMIN_KUBECONFIG" -n demo-edge get secret cloudflared-token -o name`): found → apply `edge-cloudflared.yaml` (picks up image
changes on upgrade) and `rollout status deployment/cloudflared --timeout=120s` (a repeat install restarts k3s, and
`install-remote.sh` runs `check` straight after); `NotFound` → skip; any other error → `fail`.

### §4 Token — new `bootstrap.sh tunnel-token` subcommand (sudo, terminal only)

Dispatcher: `tunnel-token) [[ $BOOTSTRAP_EUID -eq 0 ]] || fail 'run tunnel-token with sudo'; tunnel_token ;;`; usage
string updated. `tunnel_token`:
1. `[ -t 0 ]` else `fail 'tunnel-token needs a terminal'`.
2. `IFS= read -rs -p 'Cloudflare tunnel token: ' token || token=`; `printf '\n' >&2` (bash turns echo off before printing the prompt, as `bootstrap.sh:134`; EOF falls through to step 3's refusal).
3. Validate `^[A-Za-z0-9+/=_-]{40,}$` (P5) else `unset token; fail 'that does not look like a tunnel token'` — before any kubectl call.
4. `printf '%s' "$token" | kubectl --kubeconfig "$ADMIN_KUBECONFIG" -n demo-edge create secret generic cloudflared-token --from-file=token=/dev/stdin --dry-run=client -o yaml | kubectl --kubeconfig "$ADMIN_KUBECONFIG" apply -f - >/dev/null`; `unset token`.
5. With `--kubeconfig "$ADMIN_KUBECONFIG" -n demo-edge` on each: apply `edge-cloudflared.yaml`, `rollout restart deployment/cloudflared`, `rollout status deployment/cloudflared --timeout=120s`.
The token never appears in an argument, environment variable, output or log; `check_cluster` reads only the Secret's existence.

### §5 Check — `check_cluster`

Before creating any probe pod (guarded; FAIL increments `failures`):
- `PASS|FAIL|SKIP: cloudflared single connector ready` — Secret `NotFound` → `SKIP: cloudflared (no tunnel token)`
  (neither PASS nor FAIL); other read error → FAIL; present → PASS iff `spec.replicas == 1`, `status.readyReplicas == 1`
  and exactly one pod in `demo-edge` with `app=cloudflared` and no other pod in the namespace (count with `-o name` lines, so zero pods counts 0).
- `PASS|FAIL: demo-edge denies other egress` — a restricted probe pod in `demo-edge` without the `app: cloudflared`
  label, with the same restricted securityContext and `appArmorProfile: stock-demo-default` as the connector (added to the existing probe-pod cleanup list), cannot reach `1.1.1.1:80` **or** `1.1.1.1:443`; positive control:
  the same pod resolves a cluster DNS name.

### §6 README + CHANGELOG

README `## Public link (Cloudflare)`, in this order (fail-closed at Cloudflare, both reviewers BLOCKING):
1. Create the Access application for the hostname (whole hostname, empty path) with one Allow policy naming exactly the
   two emails; one-time-PIN login. Create it **before** any route.
2. Create the remotely managed tunnel and its public hostname route to `http://grafana.stock-demo.svc.cluster.local:3000`;
   turn on the route's "Protect with Access" and paste the Access application's AUD tag and team name (cloudflared
   then checks the Access token at the origin and rejects requests without one).
3. Run the one command (installs `demo-edge`; check shows `SKIP`).
4. `sudo bash deploy/demo-host/bootstrap.sh tunnel-token` in a terminal on the host; paste the token.
5. `sudo bash deploy/demo-host/bootstrap.sh check` → cloudflared PASS.
Also: the gate is dashboard state with no recurring probe — deleting or loosening the Access app makes the Grafana login
public; keep Grafana's login and anonymous access off. Uninstall: delete the route, tunnel and Access app; `kubectl
delete ns demo-edge`. Do not write "bypass", "everyone" or a Cloudflare team domain in the README. CHANGELOG one line.

## What NOT to do

- No second replica, Service, Ingress, host networking/ports/paths, NodePort or ufw change; no Grafana anonymous access.
- The token never in an argument, environment variable, repo file, realistic-looking fixture, output or log.
- No hostname, team domain, account ID or email in the repo.
- Existing-test edits: the stub edits in ## Files and the one scope-exception line; nothing else. No memory-bank, PR, hook skipping.

## Files

| File | Change |
|---|---|
| `deploy/demo-host/platform/edge.yaml` | new §1 |
| `deploy/demo-host/platform/edge-cloudflared.yaml` | new §2 |
| `deploy/demo-host/bootstrap.sh` | §3, §4, §5 |
| `deploy/demo-host/README.md`, `CHANGELOG.md` | §6 |
| `tests/test_demo_host_edge.py` | new (tests below) |
| `tests/test_demo_host.py` | (a) scope exception: add the 15 published Cloudflare ranges to `allowed_ips` (`:932`); (b) stub-only: `test_bootstrap_kubeconfig_write` (`:789-847`) kubectl stub answers `get secret cloudflared-token` with `NotFound` (rc 1, `Error from server (NotFound)`); `test_check_cluster_skips_egress_when_probe_not_ready` (`:850-875`) kubectl stub answers the same `NotFound`, and `exec` of the probe in `-n demo-edge` exits 1 (blocked) while its DNS control exits 0 |
| `tests/test_demo_host_apparmor.py` | stub-only: the kubectl stub in `setup_install` (`:93`, used by `:99`, `:112`) and the `check_cluster` test (`:120-143`) kubectl stub get the same `NotFound` answer and `demo-edge` probe answers |
| `tests/test_demo_host_https.py` (child F) | stub-only: same `NotFound` + `demo-edge` probe answers where `install_host`/`check_cluster` run |

Any other existing test that needs a change: stop and report.

## Contract readers

- **Secret `demo-edge/cloudflared-token` key `token`:** writer `bootstrap.sh tunnel-token`; reader the cloudflared pod (file mount); `install_host` and `check_cluster` read existence only (`-o name`), never the value.
- **Namespace `demo-edge` + NetworkPolicies:** writer `write_platform`; readers kube-apiserver, k3s network-policy controller, `check_cluster`.
- **Grafana Service `stock-demo/grafana:3000`:** new reader cloudflared (cluster DNS); unchanged.
- **AppArmor profile `stock-demo-default`** (`deploy/demo-host/apparmor/stock-demo-default`): new reader `edge-cloudflared.yaml` and the egress probe pod; retiring or renaming the profile must update them.
- **`tests/test_demo_host.py` `allowed_ips`:** 15 additions (scope exception).
- **Cloudflare dashboard objects (Access app/policy, tunnel, route):** operator-owned, outside the repo; E2 proves them.

## New tests (`tests/test_demo_host_edge.py`)

1. `test_edge_manifests_locked_down` — parse both YAML files: doc 0 is the restricted Namespace; exactly the four
   NetworkPolicies; both allow policies select `app: cloudflared`; cloudflare egress is TCP 7844 and 443 to exactly the
   15 published ranges (list pinned in the test); grafana egress is one `to` entry with both selectors; Deployment fields exact (replicas 1, Recreate, image P1,
   args exact, `TUNNEL_TOKEN_FILE`, secret volume `0440` read-only, no `env` value or `secretKeyRef` holding a token,
   securityContext fields incl. `allowPrivilegeEscalation: false`, `runAsGroup`, `fsGroup`, Localhost AppArmor,
   readiness `/ready` port 2000); no Service/Ingress object and none of the host-* keys.
2. `test_write_platform_applies_edge_and_connector_only_with_secret` — stub kubectl: `namespaces.yaml` then `edge.yaml`;
   Secret `NotFound` → `edge-cloudflared.yaml` not applied, rc 0; Secret found → applied; other error (`Unauthorized`) → rc ≠ 0.
3. `test_tunnel_token_never_leaks` — no terminal → refused, no kubectl call; under a pseudo-terminal (`pty.fork`) with
   canary token `CANARY` + 48 base64 chars incl. `+` and `/`: kubectl receives it **only on stdin** of `create secret`;
   no argv, environment of any child (stub dumps env), stdout, stderr, **pty master output** or call log contains it;
   invalid tokens (empty, `a b`, `x;y`, 39 chars) refused before kubectl; non-root refused.
4. `test_check_edge_lines` — Secret `NotFound` → `SKIP: cloudflared (no tunnel token)`, rc unaffected; `Unauthorized`
   → FAIL; present + ready 1/1, one pod → PASS; readyReplicas 0, replicas 2, two cloudflared pods, an extra pod → FAIL,
   rc ≠ 0; probe reaches `1.1.1.1:80` or `:443` → FAIL; DNS control fails → FAIL; probe pod is in the cleanup list.
5. `test_no_identifiers_or_open_policy_text` — README and manifests contain no `bypass`, `everyone`, Cloudflare team
   domain, email address or token-shaped string (≥40 base64 chars, ignoring `sha256:[0-9a-f]{64}` image digests); README orders "Access application" before "route".

Named mutants (count==1; listed test must go red): M-a `replicas: 2` → 1 · M-b `Recreate` → `RollingUpdate` → 1 ·
M-c token passed as `--token "$token"` → 3 · M-d `read -rs` → `read -r` → 3 (pty master) · M-e replicas 2 accepted → 4 ·
M-f allow-egress-cloudflare `podSelector: {}` → 1 · M-g SKIP counted as PASS on a non-NotFound error → 4 ·
M-h drop the AppArmor profile → 1 · M-i drop the `[ -t 0 ]` check → 3 · M-j grafana `to` split into two entries → 1 ·
M-k connector applied without the Secret → 2 · M-l `TUNNEL_TOKEN_FILE` → env `TUNNEL_TOKEN` from secretKeyRef → 1.

## Gate

`python3 -m pytest -q -rs tests/`; `shellcheck -S warning deploy/demo-host/bootstrap.sh`; `bash -n`; `make lint`.
Claude reruns under bash 5 and `/bin/bash` 3.2.

## Acceptance

```yaml
must:
  - id: M1
    text: the operator and the one named friend open https://<hostname>/ in any browser, sign in to Cloudflare Access with an emailed one-time code, then see the Grafana login and the demo dashboards
  - id: M2
    text: cloudflared runs as one locked-down connector that can reach only Cloudflare's published addresses (tunnel edges and Access keys) and Grafana, and bootstrap check reports it ready (or skipped when no token is set)
must_not:
  - id: N1
    text: anyone not on the Access list reaches Grafana (no bypass, origin reachable without Access, anonymous Grafana), or the VM opens an inbound port
    red_on_prefix: invariant (no tunnel on the base); tests 1, 5; mutants M-f, M-j; live E2 unauthenticated probes on two paths plus the Protect-with-Access origin check
  - id: N2
    text: the tunnel token appears in an argument, environment variable, output, log, repo file or Claude's context
    red_on_prefix: test 3 (canary, pty master, child env); mutants M-c, M-d, M-i, M-l
  - id: N3
    text: two connectors run on the tunnel, a pod sits broken without a token, or check reports PASS/SKIP for a missing, duplicated or unreadable connector
    red_on_prefix: tests 1, 2, 4; mutants M-a, M-b, M-e, M-g, M-k
evidence:
  - id: E1
    kind: offline
    proves: [M2, N1, N2, N3]
    command: by Claude - env -i pytest -q -rs tests/ on m4 under bash 5 and /bin/bash 3.2, shellcheck v0.9.0, pyflakes 3.2.0; pre-fix red; named mutants applied (count==1) and red
    intent: "Before anything touches the demo host, tests on a laptop show the new connector is a single locked-down program that can only talk to Cloudflare and the dashboard, that the key you paste can never show up on screen, in logs, in settings or anywhere else, and that the checks catch a missing, doubled or broken connector."
  - id: E2
    kind: live
    by: operator (creates the Access app first, then tunnel and route with Protect-with-Access, in the Cloudflare dashboard; runs the one command; pastes the token at the host prompt; signs in) and Claude (read-only probes, no credentials)
    proves: [M1, M2, N1]
    check: in README order - Access app with two emails, then tunnel + route + Protect with Access; make demo-host-install (check shows SKIP); sudo bash deploy/demo-host/bootstrap.sh tunnel-token on the host; bootstrap check shows cloudflared PASS; Claude from m4 with a User-Agent finds https://<hostname>/ and https://<hostname>/api/health both answer unauthenticated requests with a redirect to the Access login and never Grafana content; Claude reads the cloudflared log (read-only) for the origin Access validation being active; child C E3 public probe still finds every listed port closed; operator signs in with the emailed code and sees the Grafana login, then the dashboard; the friend does the same from Taiwan
    intent: "You first set up the two-person guest list in Cloudflare, then the link, then run the usual install and paste the connection key into the demo host yourself; Claude checks that a stranger opening the link (any page of it) only ever sees Cloudflare's sign-in page and that no port on the VM opened; then you and your friend each sign in with a code sent to your email and see the dashboard."
interface:
  - https://<hostname>/ (Cloudflare Access, then Grafana login)
  - sudo bash deploy/demo-host/bootstrap.sh tunnel-token (terminal only)
  - bootstrap check: cloudflared single connector ready | SKIP; demo-edge denies other egress
```

## Review history

- rev 1 (Claude, 2026-12-10).
- rev 2 (Claude, 2026-12-10): Fable and Neon both NEEDS REWORK; findings verified and folded in: Access-first ordering +
  Protect with Access + dashboard-state warning; token regex accepts `+`/`/` (P5, Neon right, Fable wrong); token via
  file mount, not env (P2 proven locally); `--protocol http2` + egress TCP 7844 to the two edge /24s only (P6, P7);
  connector applied only once the Secret exists (no broken pod on install); install/tunnel-token/check ordering;
  `podSelector` on allow policies, single combined grafana `to`, `allowPrivilegeEscalation`, `runAsGroup`, `fsGroup`;
  NotFound-only SKIP; probe on 80 and 443 with cleanup; existing-test stub edits enumerated; scope exception for two
  `allowed_ips` entries made explicit; pty-master capture; every mutant mapped to a test; P3 (exits without an edge) found by the local run.
- rev 3 (Claude, 2026-12-10): Neon round 2 NEEDS REWORK; folded in: connector apply moved to `write_platform` with
  `rollout status` (repeat install restarts k3s, then `check` runs at once); `read -rs -p` (echo off before prompt; EOF
  refused); kubeconfig/namespace spelled on every call; probe pod AppArmor stated; digest exempt from the token-shape scan;
  M-f mapped to test 1 only; zero-pod count. **Open:** "Protect with Access" makes cloudflared fetch Access keys over
  HTTPS (`ingress/middleware/jwtvalidator.go:18-43` @ 2026.12.0, `https://<team>.cloudflareaccess.com/cdn-cgi/access/certs`),
  which the 7844-only egress blocks — operator decision.
- rev 4 (Claude, 2026-12-10): operator chose option A: egress TCP 7844 + 443 to Cloudflare's 15 published IPv4 ranges
  (P9); scope exception replaced (15 ranges instead of 2); AUD tag step in README; E2 reads the origin-validation log line.
