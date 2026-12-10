# tw-stock-demo demo host: Postgres never becomes ready (AppArmor denies in-container signals on Ubuntu 26.04)

**Status:** OPEN
**Priority:** P1 (demo host has no database; no workaround yet)
**Introduced by:** pre-existing (upstream: containerd default AppArmor template before v2.3.8/v2.4.3, bundled by k3s v1.37.3+k3s1, on a host with `kernel.apparmor_restrict_unprivileged_unconfined=1`; exposed by child A `99795c9`)
**Should have been caught by:** spec (host OS, AppArmor version and k3s runc were not part of the child A proofs)
**Introducing change reviewed:** yes (both)
**Waiting on:** operator decision — since 2026-12-10 (fix route; Claude recommends A)
**Prior art:** `grep -rli 'could not send stop signal|apparmor' docs/bugs/` → none above threshold (not run: find-similar-docs)
**Repo / branch:** `tw-stock-demo`, `v0.0.21` @ `4794e81`

## Symptom (Claude, 2026-12-09 ~23:58Z, read-only as deployer over ssh)

- First `deploy.sh deploy` on kgi-vm: all objects created; `kubectl rollout`/wait timed out after 303 s, rc 1;
  record `current:` empty, `attempt: 4794e81` (record logic behaved correctly).
- `stock-demo-pg-0` 0/1 Running, 1 restart. Previous container: initdb OK, `CREATE DATABASE`, then
  `pg_ctl: could not send stop signal (PID: 47): Permission denied` → exit 1. Current container: `FATAL: the database
  system is in recovery mode` every 5 s (readiness `pg_isready`) for 5+ min.
- Grafana 1/1 Running.
- Host: Ubuntu 26.04.1, AppArmor enabled, parser 5.0.2; k3s v1.37.3+k3s1 bundled runc 1.5.3;
  `journalctl -k --since -15min | grep -c 'apparmor="DENIED".*signal'` = 177.

## Hypothesis (to test in /diagnose)

The containerd/k3s default AppArmor profile under AppArmor 5 mediates signals so that processes inside the same
container cannot signal each other (postmaster → startup/children, pg_ctl → postmaster). Anything that signals itself
fails; Grafana does not.

## Next

1. Red command: the kernel DENIED lines (operation, profile, peer) — operator `sudo journalctl -k` excerpt, or a
   deployer-run test pod that does `sh -c 'sleep 60 & kill $!'` in `stock-demo`.
2. Rank fixes: upstream k3s/containerd profile fix (version), a pinned localhost AppArmor profile, or pod
   `appArmorProfile` change (weakening — needs operator approval and a security note).
3. Fix spec as a v0.0.21 child (enabling work), proof on kgi-vm before dispatch.

## Diagnosis (Claude, 2026-12-10 ~00:30Z, read-only as deployer; light path)

**Confirmed cause.** With `kernel.apparmor_restrict_unprivileged_unconfined=1` (read on the host: `=1`, and
`apparmor_restrict_unprivileged_userns=1`), the kernel converts runc's profile change for each container into a stack,
so every container process carries the label `cri-containerd.apparmor.d//&unconfined (enforce)` (`ps -eo label` on the
host: postgres x3, grafana, coredns, metrics-server, local-path-provisioner; containerd, shims and k3s-server are plain
`unconfined`). containerd's default profile only allows `signal (send,receive) peer=cri-containerd.apparmor.d`, which
does not match the stacked peer, so **every in-container signal is denied**. Go programs survive (SIGURG is only
preemption); Postgres cannot (postmaster SIGINT/SIGUSR1/SIGKILL to its children, `pg_ctl` SIGINT to postmaster).

**Red command** (unattended, read-only, deployer is in `adm`):

```
ssh <demo-host> 'journalctl -k --since -10min -o cat | grep -c "apparmor=\"DENIED\" operation=\"signal\".*peer=\"cri-containerd.apparmor.d//&unconfined\""; KUBECONFIG=$HOME/.kube/config kubectl -n stock-demo get pod stock-demo-pg-0 --no-headers'
```

Red = count > 0 and `stock-demo-pg-0` `0/1`. Green (after a fix that only changes stock-demo pods) = no DENIED line with
`profile="stock-demo-default` or `comm="postgres"`/`comm="pg_ctl"`, and `1/1`; kube-system Go pods keep their SIGURG denials
until k3s updates, so the all-container count above does not reach 0. Fix spec:
`docs/plans/tw-stock-demo-v0.0.21-child-d-demo-host-apparmor-stacked-signal.md` (option A, operator 2026-12-10). Last 2 h on 2026-12-10: 407 DENIED, of which
signal from postgres 354 (urg 251, int 91, pwr 5, kill 4, usr1 2), pg_ctl int 1, Go programs 17 (urg); pod `0/1 Running 1`
(control: grafana `1/1 Running 0`, same label, unaffected).

**Upstream proof** (checked with `gh`, 2026-12-10):
- containerd PR #14487 "apparmor: allow signals and ptrace for stacked profile peers", merged 2026-11-16 (`447ef198ea`):
  adds `signal (send,receive) peer={{.Name}}//&unconfined,` and the matching `ptrace` rule to
  `contrib/apparmor/template.go`; shipped in containerd v2.4.3 and v2.3.8 (2026-12-03). The k3s fork
  `k3s-io/containerd` `v2.3.8-k3s1` contains the rule.
- k3s issue #15079 closed 2026-12-01: no cherry-pick; k3s takes it "in the next release cycle". k3s `go.mod` pins
  `k3s-io/containerd/v2 v2.3.7-k3s1` at both `v1.37.3+k3s1` (deployed) **and `v1.37.4-rc1+k3s1` (2026-12-09)**, so no
  k3s build carries the fix yet.

**Ruled out:** Postgres image or manifest (same label kills every container's signals; Grafana only survives because
Go ignores lost SIGURG); runc 1.5.3 itself (the stacking is the kernel sysctl's conversion, per the upstream comment
and the `=1` reading).

## Fix options (ranked)

| | Route | Security effect | Notes |
|---|---|---|---|
| **A (recommended)** | `bootstrap.sh` loads a pinned localhost profile = containerd v2.3.8 template rendered for name `stock-demo-default` plus the upstream stacked-peer `signal`/`ptrace` rules (peer `stock-demo-default//&unconfined`); stock-demo pods set `securityContext.appArmorProfile: {type: Localhost, localhostProfile: stock-demo-default}` | Same confinement as today plus exactly the upstream fix | Remove once k3s ships containerd >= v2.3.8-k3s1 (`**Fixed upstream in:**`). Needs proof on the host: a localhost profile's stacked label is `<name>//&unconfined` too (operator sudo `apparmor_parser`, then a test pod) |
| B | Wait for a k3s release with containerd >= v2.3.8 and bump the pin | none | Date unknown; `v1.37.4-rc1` still lacks it. Demo host stays down meanwhile |
| C | Postgres pod `appArmorProfile: Unconfined` | Drops AppArmor for the DB container | Weakening: operator approval + security note |
| D | Host sysctl `apparmor_restrict_unprivileged_unconfined=0` | Host-wide; reverses an Ubuntu hardening default | Rejected |

Regression seam: offline, a test that the rendered profile contains the stacked-peer rules and every stock-demo pod
spec names the localhost profile; live, the red command above goes green after deploy.

Sources: https://github.com/containerd/containerd/pull/14487 , https://github.com/containerd/containerd/issues/14485 ,
https://github.com/k3s-io/k3s/issues/15079
