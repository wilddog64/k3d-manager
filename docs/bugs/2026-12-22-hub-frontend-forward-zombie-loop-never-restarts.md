# Public frontend 502 for 28 hours: the hub's Hostinger frontend forward went zombie and its loop never restarts it

**Status:** LIVE-VERIFIED 2026-12-22 — fixed in `5a969f1a`, on the hub since the operator deployed `96306b67` and refreshed the edge; self-repair of a frozen forward is proven offline only
**Priority:** P1 (public frontend down with no visitor workaround; restored by hand, cause not fixed)
**Classified:** P1 by Neon, 2026-12-22
**Introduced by:** unknown
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Live evidence:** 2026-12-22 · run operator-refresh-edge-0529-pst · env hub-m5 · scenario FZ-E2-public-hosts-200 · commit 96306b67 · proves E2
**Evidence file:** [`docs/assets/2026-12-22-hub-frontend-forward-live-e2.txt`](../assets/2026-12-22-hub-frontend-forward-live-e2.txt)
**Fix commit:** `5a969f1a` (branch `k3d-manager-v1.52.0`)
**Triage:** v1.51.1 (P1, fixed without triage) (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Approval:** operator, 2026-12-22: "go ahead to fix P1 bug"
**Intent approved:** operator, 2026-12-22
**Intent approval words:** "yes to all" (FZ-E1 and FZ-E2, shown in chat in STE; the operator deploys, then refreshes one time)
**Also fixes:** docs/bugs/2026-12-22-hostinger-refresh-writes-argocd-keycloak-forwards-that-exit-at-start.md
**Worker:** Luna (`gpt-6-luna`), slug `v152-pf-shared-writer`; **Verifier:** Claude
**Prior art:** docs/bugs/2026-10-20-hostinger-multi-service-502-kubernetes-api-timeouts.md (exact grep) — read, different
cause (M4→Hostinger path outage); docs/bugs/2026-09-20-pf-wrapper-silent-wrong-context-and-address-blind-port-sweep.md —
read, other wrapper (ArgoCD template), FIXED; memory note on single-service zombie port-forwards (2026-08-10, Grafana)
describes the same failure for launchd-managed forwards. Similarity search: not run (hub route busy).

## What happened

- Alert `PublicEndpointDown` [critical], `job=blackbox-public-ui`, `https://frontend.3ai-talk.org/`, last status 502,
  firing since **2026-12-21 07:36 UTC**. Operator saw it on 2026-12-22.
- Claude, m4, 2026-12-22 11:36 UTC: `frontend.3ai-talk.org/` and `/healthz` → 502 from Cloudflare
  (`Error code: 502`); siblings argocd 200, grafana 302, keycloak 302.
- Hub m5 (through the operator's tmux pane; ssh from m4 to `m5-air.local` and its tailnet IP fails host-key
  verification):
  - `curl -H "Host: frontend.3ai-talk.org" http://127.0.0.2:80/` → `(52) Empty reply from server`.
  - Listener `127.0.0.2:18082` = `kubectl --context ubuntu-hostinger port-forward --address=127.0.0.2 svc/frontend
    18082:80 -n shopping-cart-apps`, pid 5332, age 1d23h; `curl http://127.0.0.2:18082/` → `(56) Connection reset by
    peer` (zombie: still listening, every connection reset).
  - Parent pid 35846 = launchd `com.k3d-manager.browser.hostinger-frontend-http` →
    `~/.local/share/k3d-manager/bin/frontend-browser-http.sh`: `while true; do … kubectl … port-forward … || sleep 2`
    (`:5-8`). It restarts the forward only when kubectl **exits**; a zombie never exits.
  - Hostinger side healthy: pod `frontend-57fd45d4cf-qp4d6` 1/1 Running, 0 restarts, age 2d2h; endpoint
    `10.42.0.168:8080`. (The pod is older than the forward, so this zombie did not follow a pod restart.)
- **Restore** (Claude, operator approval): `kill 5332` on m5; the loop started pid 37574 within 6 s; `18082` → 200, edge
  `127.0.0.2:80` → 200, public URL → 200 three times.

## Cause (read in the code at `5b356122`, 2026-12-22)

The installed loop is written by `_hostinger_write_frontend_browser_wrapper` (`scripts/lib/providers/k3s-hostinger.sh:433-451`).
It is a hand-written `while true; do kubectl port-forward …; sleep 2; done` with no health check. The Keycloak browser
forward beside it (`:677-681`) uses the shared writer `_argocd_write_port_forward_wrapper`
(`scripts/lib/port_forward_wrapper.sh:7`), whose loop asks a health URL every 5 s and restarts kubectl after 6 failures
in a row. The frontend never got that writer.

The same file has two more private copies of the shared writer, for the ArgoCD and Keycloak forwards (`:377`, `:405`).
They went out of step with the template and write scripts that exit at start: see the second bug doc.

The health URL works: `https://frontend.3ai-talk.org/healthz` → 200 (m4, 2026-12-22), and that path goes through
`127.0.0.2:18082`. During the outage the same path gave 502. A plain `kill` ended the zombie, so the shared loop's `kill`
is enough.

## Change (`scripts/lib/providers/k3s-hostinger.sh` only)

The three writers keep their names and two arguments. Each body becomes one call of the shared writer. No new helper.

```bash
function _hostinger_write_argocd_port_forward_wrapper() {
  local wrapper_path="$1" log_file="$2"
  if ! _hostinger_load_argocd_plugin || ! ( _argocd_write_port_forward_wrapper \
    "${wrapper_path}" "${log_file}" "" "" "cicd" "k3d-k3d-cluster" "svc/argocd-server" "8080" "80" \
    "http://127.0.0.1:8080/healthz" "" "127.0.0.1" "argocd-pf" ); then
    _warn "[k3s-hostinger] ArgoCD port-forward: failed to write wrapper"
  fi
}

function _hostinger_write_keycloak_port_forward_wrapper() {
  local wrapper_path="$1" log_file="$2"
  if ! _hostinger_load_argocd_plugin || ! ( _argocd_write_port_forward_wrapper \
    "${wrapper_path}" "${log_file}" "" "" "identity" "k3d-k3d-cluster" "svc/keycloak" "8880" "http" \
    "http://127.0.0.1:8880/realms/master" "" "127.0.0.1" "keycloak-pf" ); then
    _warn "[k3s-hostinger] Keycloak port-forward: failed to write wrapper"
  fi
}

function _hostinger_write_frontend_browser_wrapper() {
  local wrapper_path="$1" log_file="$2"
  _hostinger_load_argocd_plugin || return 1
  _argocd_write_port_forward_wrapper \
    "${wrapper_path}" "${log_file}" "" "" "shopping-cart-apps" "${_HOSTINGER_KUBE_CONTEXT}" "svc/frontend" "18082" "80" \
    "http://127.0.0.2:18082/healthz" "${_HOSTINGER_KUBECONFIG}" "127.0.0.2" "frontend-browser-http"
}
```

A failed ArgoCD or Keycloak write stays a warning, as now. The caller at `:688` already turns a failed frontend write
into an error, inside a subshell.

**Why `${_HOSTINGER_KUBECONFIG}` and not `~/.kube/config`:** if its context is missing, the shared loop uses the current
context (`port-forward-wrapper.sh.tmpl:29-43`). `~/.kube/config` on the hub also holds `ubuntu-k3s`, a sandbox that has
its own `svc/frontend`, so the public site could show another cluster. The old loop failed instead. Proof (Claude, m5,
2026-12-22, read only): `~/.kube/hostinger.config` holds one context, `ubuntu-hostinger`, which is also its current one,
and `get svc frontend -n shopping-cart-apps` works through it. `_hostinger_rewrite_hub_kubeconfigs` keeps its server
address equal to the main file.

**Tried in scratch** (Claude, m4, 2026-12-22, the code above, real template, stub tools, 5 s per run; same result under
bash 5 and 3.2):

| Script | Old | New |
|---|---|---|
| frontend, forward does not answer | 1 start, 0 probes | 7 starts |
| frontend, healthy | 1 start, 0 probes | 1 start, 186 probes |
| ArgoCD, healthy | exits: `line 15: ADDRESS: unbound variable` | 1 start, `healthz reachable` |
| Keycloak, healthy | exits: `line 15: ADDRESS: unbound variable` | 1 start, `healthz reachable` |

## Tests (`scripts/tests/lib/provider_contract.bats`, each by this name)

All run the **written script**, not only grep it. Fixture: scratch `HOME`, real template and shared writer, and a stub
directory first on `PATH` with `kubectl` (logs its arguments; `exec /bin/sleep 60` for `port-forward`), `curl`, `lsof`
(always exit 1) and `sleep` (`exec /bin/sleep 0.01`). The shared writer
stores the paths of `kubectl` and `curl` when it **writes** the script (`port_forward_wrapper.sh:21-26`), so put the stub
directory on `PATH` before the writer runs, and create the log directory first (the lock loop spins without it). Before
each start, assert that `KUBECTL_BIN=` and `CURL_BIN=` in the written script and `command -v lsof` are inside the stub
directory: the real `lsof` would let the loop kill a real listener. The `kubectl` stub writes its PID to a scratch file. Stop
only the script's PID and those recorded PIDs with `kill -9`, also on failure (no `pkill`): the shared loop traps `TERM` without exiting, so `kill` plus `wait` hangs (seen).

1. `hostinger frontend wrapper restarts a forward that listens but does not answer` — `curl` succeeds once, then fails.
   `kubectl port-forward` starts at least twice; the first process is gone.
2. `hostinger frontend wrapper leaves a healthy forward alone` — control: `curl` always succeeds and has been called at
   least 20 times; `port-forward` started exactly once.
3. `hostinger frontend wrapper keeps its address, service and context` — the logged arguments hold
   `--context ubuntu-hostinger`, `--address=127.0.0.2`, `svc/frontend`, `-n shopping-cart-apps`, `18082:80`; `curl` was
   asked for `http://127.0.0.2:18082/healthz`.
4. `hostinger argocd and keycloak wrappers start and reach the health check` — both scripts, run with `env -i` plus
   `HOME` and the stub `PATH`, write `healthz reachable` to their log; arguments hold `svc/argocd-server` `-n cicd`
   `8080:80`, and `svc/keycloak` `-n identity` `8880:http`.
5. `hostinger frontend wrapper never uses another cluster` — the `kubectl` stub answers by `$KUBECONFIG`: with
   `~/.kube/config` the context `ubuntu-hostinger` is missing and the current context is `ubuntu-k3s`; with
   `~/.kube/hostinger.config` no context exists. `port-forward` starts at least once, always with
   `KUBECONFIG=$HOME/.kube/hostinger.config`, and never with `ubuntu-k3s` in its arguments.

Existing test `_hostinger_refresh_access_layer restarts argocd port-forward before cloudflared` greps the old one-line
frontend command (`--context "ubuntu-hostinger" .*--address=127\.0\.0\.2`). Replace that grep by three: `ADDRESS=127.0.0.2`,
`CONTEXT=ubuntu-hostinger`, `HEALTHZ_URL=http://127.0.0.2:18082/healthz`. Its other asserts stay.

Mutants (Claude): frontend back to the old body (test 1 red); health URL on `127.0.0.1` (3 red); address `127.0.0.1`
(3 red); health result inverted
in the template copy (2 red); kubeconfig back to `~/.kube/config` (5 red); `$ADDRESS` removed from the shared `envsubst` list (4 red).

## Files

| File | Change |
|---|---|
| `scripts/lib/providers/k3s-hostinger.sh` | the three functions above |
| `scripts/tests/lib/provider_contract.bats` | five new tests, one grep replaced |

Claude adds the changelog line after landing (batch 1 has that file open now). Do not edit it.

## Contract readers

| Contract | Readers and writers | What changes |
|---|---|---|
| `bin/frontend-browser-http.sh` | writers: `k3s-hostinger.sh:688`; `bin/cluster-up:1646`, `bin/cluster-refresh:524` (sandbox labels, not changed). Reader: launchd `com.k3d-manager.browser.hostinger-frontend-http` | Hostinger content gets the health check |
| `127.0.0.2:18082` | readers: cloudflared (`scripts/etc/cloudflared/config.yml:14`, `cloudflared-config.yml.tmpl:11`, `cloudflared/origins.tsv:3-4`); relay `127.0.0.2:80` (`bin/install-browser-relays.sh:51`) | same address and port |
| `bin/argocd-port-forward.sh`, `bin/keycloak-port-forward.sh` | writers: `k3s-hostinger.sh:764-765`, `bin/cluster-up:781`, `:1701`, `bin/hub-restore:183-184` (uses the shared writer already); readers: their launchd agents | same values; the script now starts |
| `~/.kube/hostinger.config` | writers: `k3s-hostinger.sh:96`, `:143`; remover: `:1256` (teardown); readers: `:156`, `:529` | new reader: the frontend forward |
| log files | the three `logs/*.log`; the shared loop adds `<log>.lock` | frontend log lines change text |

## What NOT to do

- Do not change the template, `port_forward_wrapper.sh`, `bin/cluster-up`, `bin/cluster-refresh` or the Hermes repairs.
- Do not change ports, addresses, namespaces, contexts or launchd labels. Do not run `make refresh-edge` or `launchctl`.
- Do not commit, open a pull request or edit `memory-bank/`.

Left out on purpose: the sandbox copies in `bin/cluster-up:1646` and `bin/cluster-refresh:524` have no health check
either, but the sandbox lives for hours, not days. A Hermes repair for this case stays an ideas row.

## Acceptance

```yaml
must:
  - id: FZ-1
    text: A frontend forward that listens but does not answer is restarted by its own loop.
  - id: FZ-2
    text: The ArgoCD and Keycloak forward scripts written by the Hostinger refresh start and reach their health check.
must_not:
  - id: FZ-N1
    text: The frontend loop waits forever on a forward that does not answer.   # test 1, red on 5b356122
  - id: FZ-N2
    text: The Hostinger refresh writes a forward script that exits at start.   # test 4, red on 5b356122
  - id: FZ-N3
    text: A healthy forward is restarted.   # test 2; mutant - health result inverted
  - id: FZ-N4
    text: The frontend forward moves to another address, service or cluster.   # tests 3, 5; mutants - address, health URL, kubeconfig
evidence:
  - id: FZ-E1
    proves: [FZ-1, FZ-2, FZ-N1, FZ-N2, FZ-N3, FZ-N4]
    kind: offline
    intent: "On this Mac, Claude runs the three written scripts with test programs. The frontend script restarts a connection that does not answer, and does not touch a good connection. The ArgoCD and Keycloak scripts start correctly."
    command: by Claude on m4 - bats under bash 5 and bash 3.2, red on 5b356122, the named mutants
  - id: FZ-E2
    proves: [FZ-2, FZ-N2, FZ-N4]
    kind: live
    intent: "After you deploy this fix to the hub, you refresh the public connections one time. The frontend, ArgoCD and Keycloak sites then open, and each of the three logs says that its health check is good."
    command: by the operator on m5 - make hub-deploy REF=<landed>, then make refresh-edge CLUSTER_PROVIDER=k3s-hostinger; Claude reads the three URLs and logs
interface:
  - scripts/lib/providers/k3s-hostinger.sh three writer functions, same names and arguments
```

A real zombie cannot be made on demand on the hub, so FZ-1 is proved offline only; the next real one is its live proof.

## Review record

- Neon `review-pf-shared-writer-neon`, 2026-12-22, blind: READY WITH FIXES, 4 findings, all taken in (stub paths at write
  time and PID cleanup; missing readers and writer; context fallback, so `hostinger.config` and test 5; mutant list).
  Full text: `docs/reviews/2026-12-22-pf-shared-writer-neon.md`.

## Verification (Claude, m4, 2026-12-22)

- Production diff matches the spec. Claude rewrote Luna's five tests: cleanup in `teardown`, a check that the stubs are in
  use before a script starts, and waits for a result in place of fixed sleeps. Claude also replaced the refresh test's text
  match with exact address, context and health URL checks.
- Five tests: red on the old code (5 of 5); green on the new code under bash 5 and 3.2.
- Mutants, number of red tests: old frontend body 4, health URL 1, address 1, health inverted 2, main kubeconfig 2,
  no `$ADDRESS` 5, other service 1. All seven caught.
- Full `provider_contract.bats`, old code: bash 5 64 of 64; bash 3.2 6 failures, which are there without this fix.
  `argocd.bats` fails 47 of 47 under bash 3.2 with the old code too (`declare -A` in `vault.sh`).
- Full `make test` and `make test-pytest`: no complete result (Luna stopped both). CI on the pushed commit covers them.
- CHANGELOG line: not added yet; the batch 1 dispatch holds that file.

## Live check FZ-E2 (Claude, 2026-12-22 05:29-05:31 PST)

The operator ran `make hub-deploy REF=96306b67…` and `make refresh-edge CLUSTER_PROVIDER=k3s-hostinger`. After that:

- Public frontend `/` and `/healthz`, Argo CD and Keycloak all answered 200.
- The frontend log on the hub, from the new script: "healthz reachable" (kubeconfig `hostinger.config`, address 127.0.0.2,
  context `ubuntu-hostinger`).

**Outage times, corrected:** the alert ran from 2026-12-21 07:36 UTC to 2026-12-22 11:42 UTC (28 h 6 min). The end was the
restart by hand, not this fix; the deploy came later.

**Not proven live:** that the new loop repairs a frozen connection by itself. Only the offline tests and mutants show it.
