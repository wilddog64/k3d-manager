# tw-stock-demo demo host: Postgres never becomes ready (AppArmor denies in-container signals on Ubuntu 26.04)

**Status:** OPEN
**Priority:** P1 (demo host has no database; no workaround yet)
**Introduced by:** pre-existing (child A, tw-stock-demo `99795c9`, first live run on Ubuntu 26.04.1)
**Should have been caught by:** spec (host OS, AppArmor version and k3s runc were not part of the child A proofs)
**Introducing change reviewed:** yes (both)
**Waiting on:** investigation — since 2026-12-09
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
