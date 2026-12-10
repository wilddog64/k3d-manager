# tw-stock-demo v0.0.21 child D — demo host AppArmor profile that lets container processes signal each other

**Status:** DRAFT — rev 1, 2026-12-10 (Claude); proof P6 (operator, on the demo host) pending; reviews pending
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`; enabling work for child A/B/C live evidence
**Bug:** `docs/bugs/2026-12-09-tw-stock-demo-demo-host-postgres-apparmor-signal-denied.md` (P1, diagnosed 2026-12-10)
**Approval:** operator 2026-12-10: "yes, go ahead to write a fix spec for option a as v0.0.21 child"
**Intent approved:** pending
**Repo / branch:** `tw-stock-demo`, `v0.0.21`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Dispatch order:** after child C lands (both edit `CHANGELOG.md` and `deploy/demo-host/README.md`; one dispatch per file)
**Risk:** medium (root-installed kernel policy on a customer-facing host; fails closed if absent)

## Goal

Postgres on the demo host never becomes ready because AppArmor blocks every signal between processes inside a
container. Load a pinned AppArmor profile equal to containerd's fixed upstream default (v2.3.8-k3s1) and run every
stock-demo pod under it, so Postgres can signal its own processes while confinement stays exactly as strict as
upstream's. Remove it once k3s bundles the fixed containerd.

## Cause (from the bug's Diagnosis; read-only, 2026-12-10)

- Host `kernel.apparmor_restrict_unprivileged_unconfined=1` makes the kernel turn runc's profile change into a stack:
  container processes are labelled `cri-containerd.apparmor.d//&unconfined (enforce)`.
- k3s `v1.37.3+k3s1` bundles containerd `v2.3.7-k3s1`; its generated profile allows
  `signal (send,receive) peer=cri-containerd.apparmor.d` only, which does not match the stacked peer. 407 kernel
  DENIED events in 2 h (postgres SIGINT/SIGUSR1/SIGKILL, `pg_ctl` SIGINT); `stock-demo-pg-0` stays `0/1`.
- Upstream fix: containerd PR #14487 (merged 2026-11-16) adds `signal (send,receive) peer={{.Name}}//&unconfined,` and
  `ptrace (trace,tracedby,read,readby) peer={{.Name}}//&unconfined,`; shipped in containerd v2.3.8 / v2.4.3 and the
  k3s fork `v2.3.8-k3s1` (commit `c10d8e0f65ad`). k3s declined a cherry-pick (issue #15079); `v1.37.4-rc1+k3s1`
  (2026-12-09) still pins `v2.3.7-k3s1`.

## Proofs (external behaviour, before dispatch)

| # | Question | Answer and source |
|---|---|---|
| P1 | Template text of the fixed profile | `k3s-io/containerd` `contrib/apparmor/template.go` at tag `v2.3.8-k3s1`, `defaultTemplate` lines 42–106 (fetched with `gh api`, Claude, 2026-12-10). Diff vs `v2.3.7-k3s1`: adds `deny network alg,`, `deny network vsock,`, and the two stacked-peer rules above. |
| P2 | Template inputs on this host | `loadData` (`template.go:127-163`): `Abi=abi/3.0` if `/etc/apparmor.d/abi/3.0` exists; `#include <tunables/global>` and `#include <abstractions/base>` if present; `DaemonProfile` = containerd's own label; `RootlessKit` = path or empty. Demo host (Claude, read-only, 2026-12-10): `abi/3.0` yes, `tunables/global` yes, `abstractions/base` yes, no `rootlesskit`; containerd label `unconfined` (`ps -eo label`); `apparmor_parser` 5.0.2; `/sys/module/apparmor/parameters/enabled` = `Y`. |
| P3 | Field and admission (live-proved by P6, which creates the pod in `stock-demo`) | `spec.securityContext.appArmorProfile` `{type: Localhost, localhostProfile: <name>}` (GA since Kubernetes 1.31; server is v1.37.3). `stock-demo` namespace enforces PodSecurity `baseline` (`platform/namespaces.yaml:6`), which allows `Localhost` profiles. A pod naming a profile the node has not loaded is refused by the kubelet (fails closed). |
| P4 | Survives reboot before pods start | `apparmor.service` (`DefaultDependencies=no`, `Before=sysinit.target`, `ExecStart=/lib/apparmor/apparmor.systemd reload`) loads every profile under `/etc/apparmor.d`; `k3s.service` is `After=sysinit.target`. Demo host, read-only, 2026-12-10. |
| P5 | Hub unaffected | The hub's ArgoCD app (`k3d-manager` `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:29-34`) renders the repo-root `kustomization.yaml`, which reads `deploy/postgres.yaml`, `deploy/jobs.yaml`, `deploy/live.yaml` directly. Those files are not changed; only the demo-host overlay is patched. |
| P7 | Profile compiles on the host's parser | `apparmor_parser -Q -K` (compile only: no kernel load, no cache) as the deployer on the demo host, 2026-12-10, AppArmor 5.0.2, on `docs/assets/2026-12-10-stock-demo-default.apparmor`: rc 0; `-p` output keeps both `//&unconfined` rules; temp file removed. |
| P6 | **Does a Localhost profile get the stacked label too, and does the stacked-peer rule then allow the signal?** | **Pending — operator, on the demo host, before dispatch** (script below). Expected: profile pod label `stock-demo-default//&unconfined (enforce)`, in-pod `kill` succeeds (`rc=143`); control pod under the runtime default: `kill` fails `Permission denied`. If the label is not stacked, or the kill still fails, this spec is wrong and goes back to the bug. |

### P6 script (operator; sudo; nothing persists: `/tmp` file, unloaded at the end)

Run on the demo host from the v0.0.21 checkout after this spec is pushed (the profile file comes from the spec's
rendered text, saved by Claude as `docs/assets/2026-12-10-stock-demo-default.apparmor` in k3d-manager and copied over):

```bash
set -euo pipefail
sudo apparmor_parser -r /tmp/stock-demo-default
sudo grep -x 'stock-demo-default (enforce)' /sys/kernel/security/apparmor/profiles
for mode in localhost control; do
  if [ "$mode" = localhost ]; then aa='appArmorProfile: {type: Localhost, localhostProfile: stock-demo-default}'; else aa='appArmorProfile: {type: RuntimeDefault}'; fi
  sudo k3s kubectl -n stock-demo apply -f - <<EOF
apiVersion: v1
kind: Pod
metadata: {name: aa-probe-$mode}
spec:
  restartPolicy: Never
  securityContext: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: {type: RuntimeDefault}, $aa}
  containers:
  - name: p
    image: busybox:1.36.1@sha256:73aaf090f3d85aa34ee199857f03fa3a95c8ede2ffd4cc2cdb5b94e566b11662
    command: ["sh", "-c", "sleep 300"]
    securityContext: {allowPrivilegeEscalation: false, capabilities: {drop: [ALL]}}
EOF
  sudo k3s kubectl -n stock-demo wait --for=condition=Ready pod/aa-probe-$mode --timeout=120s
  echo "== $mode label:"; ps -eo label,args | grep -F 'sleep 300' | grep -v -e grep -e kubectl || true
  echo "== $mode in-pod signal:"; sudo k3s kubectl -n stock-demo exec aa-probe-$mode -- sh -c 'sleep 60 & p=$!; kill -TERM "$p"; wait "$p"; echo rc=$?' || true
  sudo k3s kubectl -n stock-demo delete pod aa-probe-$mode --wait=true
done
sudo apparmor_parser -R /tmp/stock-demo-default
```

Paste the output to Claude (no secrets in it). Claude records it here with host-free wording.

## Change

### 1. Profile file (new): `deploy/demo-host/apparmor/stock-demo-default`

The upstream `defaultTemplate` rendered with the P2 inputs and `Name=stock-demo-default`, plus a header comment
(source repo, tag, commit, Apache-2.0 notice, why pinned, removal condition). Rule content, exactly:

```
abi <abi/3.0>,
#include <tunables/global>

profile stock-demo-default flags=(attach_disconnected,mediate_deleted) {
  #include <abstractions/base>

  network,
  deny network alg,
  deny network vsock,
  capability,
  file,
  umount,
  signal (receive) peer=unconfined,
  signal (receive) peer=runc,
  signal (receive) peer=crun,
  signal (receive) peer=unconfined,
  signal (send,receive) peer=stock-demo-default,
  signal (send,receive) peer=stock-demo-default//&unconfined,

  deny @{PROC}/* w,
  deny @{PROC}/{[^1-9/],[^1-9/][^0-9/],[^1-9s/][^0-9y/][^0-9s/],[^1-9/][^0-9/][^0-9/][^0-9/]*}/** w,
  deny @{PROC}/sys/[^k]** w,
  deny @{PROC}/sys/kernel/{?,??,[^s][^h][^m]**} w,
  deny @{PROC}/sysrq-trigger rwklx,
  deny @{PROC}/kcore rwklx,

  deny mount,

  deny /sys/[^f]*/** wklx,
  deny /sys/f[^s]*/** wklx,
  deny /sys/fs/[^c]*/** wklx,
  deny /sys/fs/c[^g]*/** wklx,
  deny /sys/fs/cg[^r]*/** wklx,
  deny /sys/firmware/** rwklx,
  deny /sys/devices/virtual/powercap/** rwklx,
  deny /sys/kernel/security/** rwklx,

  ptrace (trace,tracedby,read,readby) peer=stock-demo-default,
  ptrace (trace,tracedby,read,readby) peer=stock-demo-default//&unconfined,
}
```

(The second `peer=unconfined` line is the template's `DaemonProfile` rule rendered with containerd's label; it is kept
so the file stays a faithful rendering.)

### 2. Test fixture (new): `tests/fixtures/containerd-apparmor-template-v2.3.8-k3s1.tmpl`

Byte-for-byte copy of `template.go` lines 43–105 at `k3s-io/containerd` `v2.3.8-k3s1` (the text between the backticks),
preceded by a comment block: source URL, tag, commit `c10d8e0f65ad`, fetch date, Apache-2.0 notice. The worker fetches
it with `gh api 'repos/k3s-io/containerd/contents/contrib/apparmor/template.go?ref=v2.3.8-k3s1'`; Claude diffs it
against the same source during verification.

### 3. `deploy/demo-host/bootstrap.sh`

- New `install_apparmor_profile`, called from `install_host` after `install_k3s` and before `write_platform`:
  - fail closed (`fail '...'`) unless `$APPARMOR_ENABLED_FILE` (default `/sys/module/apparmor/parameters/enabled`)
    reads `Y` and `apparmor_parser` is on `PATH`;
  - `install -d -m 0755 "$ETC_DIR/apparmor.d"`; `install -m 0644 "$ROOT_DIR/deploy/demo-host/apparmor/stock-demo-default"
    "$ETC_DIR/apparmor.d/stock-demo-default"`; `apparmor_parser -r -W "$ETC_DIR/apparmor.d/stock-demo-default"`;
  - then require the exact line `stock-demo-default (enforce)` in `$APPARMOR_PROFILES_FILE` (default
    `/sys/kernel/security/apparmor/profiles`), else `fail`.
- `check_cluster`: (a) a `PASS/FAIL: AppArmor profile stock-demo-default loaded` line from the same profiles-file test;
  (b) the `stock-demo` netcheck pod gains pod-level `appArmorProfile: {type: Localhost, localhostProfile:
  stock-demo-default}` and, after the DNS check, runs `sh -c 'sleep 60 & p=$!; kill -TERM "$p"; wait "$p"; [ $? -eq 143 ]'`
  → `PASS: stock-demo in-container signal` / `FAIL: stock-demo in-container signal`, counted in `failures`. The
  `kgi-collector` netcheck pod is unchanged.
- New variables at the top with the others: `APPARMOR_ENABLED_FILE`, `APPARMOR_PROFILES_FILE` (env-overridable, used by
  tests). Nothing else in the file changes.

### 4. `deploy/demo-host/app/kustomization.yaml`

Add one strategic-merge patch per workload, setting only pod-level `securityContext.appArmorProfile: {type: Localhost,
localhostProfile: stock-demo-default}`: StatefulSet `stock-demo-pg`, Job `stock-demo-backfill` (merge into the existing
patch or add a second one; the `demo-host/phase` label must stay), CronJob `stock-demo-daily`
(`spec.jobTemplate.spec.template.spec`), Deployment `grafana`, CronJob `stock-demo-pg-backup`. Container-level
`securityContext` stays untouched (`tests/test_demo_host.py` asserts Grafana's exactly).

### 5. `deploy/demo-host/deploy.sh`

The restore Job heredoc (`:169`): add `appArmorProfile: {type: Localhost, localhostProfile: stock-demo-default}` to the
pod-level `securityContext` map. Nothing else changes.

### 6. README and CHANGELOG

`deploy/demo-host/README.md`: a short "AppArmor" note (why the profile exists, that bootstrap loads it, that pods fail
to start if it is missing, and the removal condition). `CHANGELOG.md` v0.0.21: one line.

### Worker rules and gate

- Read `deploy/demo-host/bootstrap.sh`, `deploy.sh`, `app/kustomization.yaml` and `tests/test_demo_host.py` in full
  before editing. Bash 3.2 compatible (no `mapfile`, `${v,,}`, associative arrays). LF only. No unsolicited refactors.
- New tests must **run** the code (bootstrap functions via `run_bootstrap`, the overlay via `build_overlay`, the restore
  drill via `deploy_harness`); a test that only searches source text does not count, except tests 2 and 9 which are
  about file content by design.
- Gate, with each output pasted: `python3 -m pytest -q tests/` (overlay tests must run, not skip: kustomize or kubectl on
  PATH), `shellcheck -S warning deploy/demo-host/bootstrap.sh deploy/demo-host/deploy.sh`, `bash -n` on both, and a table
  of every named mutant (count asserted == 1, test, red). If `make lint` cannot run for a missing tool, say so; do not
  install it.
- Do not update `memory-bank/`, open a PR, skip hooks (`--no-verify`), or touch files outside `## Files`. Claude commits
  and lands.

### Exit (removal condition, recorded in the profile header and README)

When `K3S_VERSION` moves to a k3s release whose `go.mod` pins `k3s-io/containerd/v2 >= v2.3.8-k3s1`: remove the profile,
the patches, the restore-Job field and the check lines in one change, and re-run the bug's red command (must stay green).
A next-release plan stub records it (out-of-band project: no ideas row). Future workloads (the KGI collector in
`kgi-collector`) must name the same profile until then; the collector's own spec carries that.

## What NOT to do

- Do not change `deploy/postgres.yaml`, `deploy/jobs.yaml`, `deploy/live.yaml`, the repo-root `kustomization.yaml`, or
  anything the hub renders (P5).
- Do not use `Unconfined`, do not touch the `apparmor_restrict_unprivileged_unconfined` sysctl, do not loosen any rule
  beyond the upstream v2.3.8 text, do not add `complain` mode.
- Do not edit `/etc/apparmor.d` paths outside `$ETC_DIR/apparmor.d/stock-demo-default`; do not unload or replace any other
  profile.
- Do not change container-level `securityContext`, images, the `kgi-collector` namespace or its netcheck pod.
- No host identifiers in the repo; do not modify `.github/workflows/ci.yml`; do not change existing tests beyond the two
  env/stub-only edits named under `## Files`.

## Files

| File | Change |
|---|---|
| `deploy/demo-host/apparmor/stock-demo-default` | new (§1) |
| `tests/fixtures/containerd-apparmor-template-v2.3.8-k3s1.tmpl` | new (§2) |
| `deploy/demo-host/bootstrap.sh` | `install_apparmor_profile`, check lines, two env variables (§3) |
| `deploy/demo-host/app/kustomization.yaml` | five pod-level patches (§4) |
| `deploy/demo-host/deploy.sh` | restore Job pod `securityContext` field (§5) |
| `deploy/demo-host/README.md`, `CHANGELOG.md` | §6 |
| `tests/test_demo_host_apparmor.py` | new (tests below) |
| `tests/test_demo_host.py` | two env-only edits, listed below; no assertion changes |

Existing tests that reach the new code (grep, `v0.0.21` @ `4794e81`):

- `test_bootstrap_kubeconfig_write` (`tests/test_demo_host.py:789`), `install` branch: runs the real `install_host` with
  no `ETC_DIR` and no AppArmor files, so the new step would fail it. **Edit (env and stub only):** in the `install`
  branch add `ETC_DIR=<case>/etc`, `APPARMOR_ENABLED_FILE=<case>/aa-enabled` (content `Y`),
  `APPARMOR_PROFILES_FILE=<case>/aa-profiles`, and a `write_stub(bindir / "apparmor_parser", …)` that appends
  `stock-demo-default (enforce)` to `$APPARMOR_PROFILES_FILE`. No assertion is changed or removed.
- `test_check_cluster_skips_egress_when_probe_not_ready` (`:847`): its second run expects rc 0 and would fail on the
  missing profiles file. **Edit (env only):** pass `APPARMOR_PROFILES_FILE=<tmp>/aa-profiles` holding the line
  `stock-demo-default (enforce)`. Its kubectl stub already answers the new signal `exec` with rc 0. No assertion changes.
- Must stay green unchanged: `test_bootstrap_preflight_refuses` (preflight is unchanged), `test_bootstrap_datastore_copy`,
  `test_grafana_pinned_and_locked_down` and `test_backup_cronjob_locked_down` (container-level only), the deploy/restore
  harness tests (no test pins the restore Job's `securityContext` text), the host-identifier scan (`:927`, now also covers
  the profile file) and the shellcheck test (`:940`). Any other existing test that needs a change: stop and report
  (frozen-spec rule), do not edit it.

## Contract readers

| Contract | Writers | Readers (grep, `v0.0.21` @ `4794e81`) | Change |
|---|---|---|---|
| AppArmor profile name `stock-demo-default` (new) | `apparmor/stock-demo-default`, `bootstrap.sh install_apparmor_profile` | `app/kustomization.yaml` patches, `deploy.sh` restore Job, `bootstrap.sh check_cluster` | new |
| Pod `securityContext` of demo-host workloads | `deploy/postgres.yaml:27`, `deploy/jobs.yaml:17,67`, `app/grafana.yaml:27-32`, `app/pg-backup.yaml:31-36`, `deploy.sh:169` | kubelet; `tests/test_demo_host.py` (container-level only) | overlay patches add `appArmorProfile`; base files unchanged |
| `bootstrap.sh check` output lines | `bootstrap.sh check_cluster` | operator, child C wrapper phase 2 (exit code only), README | two new lines |
| `install_host` order | `bootstrap.sh:197-211` | child C wrapper (calls `install` unchanged) | new step between `install_k3s` and `write_platform` |

## New tests (`tests/test_demo_host_apparmor.py`)

Fixtures assert their target first (scratch `ETC_DIR`, stub dir first on `PATH`, fake profiles/enabled files under
`tmp_path`). Reuse `tests/test_demo_host.py` helpers by import (`shell_env`, `run_bootstrap`, `write_stub`,
`build_overlay`, `deploy_harness`) without editing that file.

1. `test_profile_matches_upstream_template` — render the fixture with a minimal renderer in the test (`{{if .Abi}}` →
   `abi <abi/3.0>,`; `{{range .Imports}}` → `#include <tunables/global>`; `{{range .InnerImports}}` →
   `#include <abstractions/base>`; `{{.Name}}` → `stock-demo-default`; `{{.DaemonProfile}}` → `unconfined`;
   `{{if .RootlessKit}}…{{end}}` removed); compare the ordered list of non-blank, comment-stripped lines with the profile
   file's. Mutants: drop the stacked `signal` line; drop the stacked `ptrace` line; drop `deny network alg,`; change
   `deny mount,` to `mount,` — each red.
2. `test_fixture_is_the_pinned_upstream_text` — fixture header names tag `v2.3.8-k3s1` and commit `c10d8e0f65ad`; body
   contains both `{{.Name}}//&unconfined` rules (guards a fixture swapped for the unfixed v2.3.7 text). Mutant: delete the
   stacked signal line from the fixture.
3. `test_every_demo_pod_template_uses_profile` — `build_overlay()`; every pod template (StatefulSet, Deployment, Job,
   CronJob `jobTemplate`) has pod-level `appArmorProfile == {"type": "Localhost", "localhostProfile": "stock-demo-default"}`;
   the set of workloads checked equals {stock-demo-pg, stock-demo-backfill, stock-demo-daily, grafana,
   stock-demo-pg-backup} (so a new workload without the patch fails). Mutant: delete the grafana patch.
4. `test_base_manifests_have_no_apparmor` — `deploy/postgres.yaml`, `deploy/jobs.yaml`, `deploy/live.yaml` and
   `build_root()` output contain no `appArmorProfile` (hub safety, P5). Positive control: the overlay does.
5. `test_restore_job_uses_profile` — through `deploy_harness`, a `restore` drill's applied Job manifest has the pod-level
   field. Mutant: remove it from the heredoc.
6. `test_bootstrap_installs_and_loads_profile_before_platform` — stub `apparmor_parser` (records argv; writes
   `stock-demo-default (enforce)` into the fake profiles file), stub kubectl/k3s as the existing install tests do:
   the profile lands at `$ETC_DIR/apparmor.d/stock-demo-default` mode 0644 byte-equal to the repo file; parser argv is
   exactly `-r -W <that path>`; the call log shows it before the first `kubectl … apply` of `platform/`. Mutants: call
   it after `write_platform`; drop `-r`.
7. `test_bootstrap_fails_closed_without_apparmor` — enabled file `N` → install fails, no parser call, no platform apply;
   parser missing from `PATH` → same; parser succeeds but profiles file lacks the line → fails. Control: `Y` + parser +
   line → proceeds. Mutants: drop the enabled check; drop the loaded-line check.
8. `test_check_reports_profile_and_signal` — stub kubectl for `check_cluster` (as `:847` does): the stock-demo netcheck
   manifest carries the Localhost profile and the kgi-collector one does not; exec of the signal command → rc 0 prints
   `PASS: stock-demo in-container signal`, rc 1 prints `FAIL: …` and the function returns non-zero; profiles file
   without the line → `FAIL: AppArmor profile stock-demo-default loaded`. Mutant: signal FAIL not counted.
9. `test_profile_has_no_widening` — the profile has no `complain`, no `Unconfined`/`unconfined` other than the two
   `signal (receive) peer=unconfined,` lines, and no rule absent from the rendered template (covered by 1; this test
   scans the overlay and `deploy.sh` for `type: Unconfined`). Mutant: set the pg patch to `Unconfined`.

## Acceptance

```yaml
must:
  - id: M1
    text: bootstrap install loads a pinned AppArmor profile equal to containerd v2.3.8-k3s1's default (rendered for this host) before any platform object is applied, and refuses to continue when AppArmor is off, the parser is missing, or the profile did not load
  - id: M2
    text: every stock-demo pod the demo host runs (Postgres, backfill, daily, Grafana, backup, restore drill) runs under that profile, and bootstrap check reports the profile loaded and a working in-container signal
  - id: M3
    text: on the demo host, Postgres becomes ready and the kernel logs no denials for processes under stock-demo-default and none from postgres or pg_ctl (kube-system pods keep the k3s default profile and its SIGURG denials until k3s updates; out of scope)
must_not:
  - id: N1
    text: the profile allows anything the upstream v2.3.8-k3s1 default does not, or any stock-demo pod runs Unconfined, or the host sysctl is changed
    red_on_prefix: invariant (no profile on 4794e81); tests 1, 2, 9 with named mutants
  - id: N2
    text: a pod starts under the old denying default because the profile was not installed or loaded (silent fallback)
    red_on_prefix: invariant; tests 6, 7 with named mutants (kubelet refuses an unloaded Localhost profile: P3)
  - id: N3
    text: anything the hub renders changes
    red_on_prefix: invariant; test 4 with positive control
  - id: N4
    text: a demo-host workload lacks the profile
    red_on_prefix: test 3 red on 4794e81 (no workload has it); test 5 red on 4794e81
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2, N3, N4]
    command: by Claude - env -i HOME PATH(BSD+Homebrew) TMPDIR REQUIRE_SHELLCHECK=1 python3 -m pytest -q tests/ (with kustomize or kubectl present so overlay tests run, not skip) under bash 5 and /bin/bash 3.2 on m4; make lint; shellcheck 0.9.0 (CI's pinned image) on bootstrap.sh and deploy.sh; fixture diffed against the gh-fetched template.go lines 43-105; tests 3 and 5 red on 4794e81; each named mutant applied (count asserted) and red
    intent: "Before anything touches the demo host, tests show the new security profile is word-for-word containerd's fixed version (nothing looser), that every demo program is set to use it while the hub's copy is untouched, and that the install stops instead of carrying on if the profile cannot be loaded."
  - id: E2
    kind: live
    by: operator (runs the install with sudo, e.g. through child C's one command) and Claude (reads the result, read-only)
    proves: [M1, M2, M3]
    check: after child D lands, operator runs bootstrap install + check at the v0.0.21 head outside demo hours (re-run; brief k3s restart); check shows "PASS: AppArmor profile stock-demo-default loaded" and "PASS: stock-demo in-container signal"; Claude, as deployer, runs deploy.sh deploy, then for the 10 minutes after it: journalctl -k -o cat | grep 'apparmor="DENIED"' | grep -c -e 'profile="stock-demo-default' -e 'comm="postgres"' -e 'comm="pg_ctl"' = 0 (control: the same window's count of kube-system stacked-label denials is > 0, proving the journal read works) and stock-demo-pg-0 1/1; ps -eo label shows postgres under stock-demo-default//&unconfined
    intent: "After you re-run the install on the demo host, its checks say the new profile is loaded and that programs inside the demo containers can signal each other; Claude then deploys and confirms the database starts and the kernel stops blocking it."
interface:
  - deploy/demo-host/apparmor/stock-demo-default (profile name stock-demo-default)
  - bootstrap.sh install (new step), check (two new lines); env APPARMOR_ENABLED_FILE, APPARMOR_PROFILES_FILE (tests)
  - pod-level securityContext.appArmorProfile Localhost/stock-demo-default on the five overlay workloads and the restore Job
```

## Operator live steps (not the worker)

1. Before dispatch: run the P6 script and paste the output.
2. After land (and child C landed): install + check at the v0.0.21 head (`make demo-host-install HOST=<ssh-host> REF=<head>`
   or the manual steps), outside demo hours. Rollback: `git checkout` the previous ref and re-run install (the profile file
   stays loaded and is harmless; `sudo apparmor_parser -R /etc/apparmor.d/stock-demo-default` and remove the file only
   after no pod names it).

## Review history

- None yet: `/spec-review`, then Neon blind review (medium risk), then intents to the operator.
