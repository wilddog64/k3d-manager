# tw-stock-demo v0.0.21 child B — demo host undo: deploy record, rollback, nightly database backup, datastore snapshot

**Status:** DRAFT — rev 1, 2026-12-09 (Claude); Neon review next, then intents
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`; builds on child A
`docs/plans/tw-stock-demo-v0.0.21-child-a-demo-host-infra.md` (landed tw-stock-demo@99795c9)
**Proposal:** `docs/plans/proposal-cheap-undo-and-risk-tiered-auto-land.md` item A1 (accepted 2026-12-09)
**Approval:** operator 2026-12-09: proposal "Yes" (A1 next, before the friend's first demo); "You can go ahead to write undo spec"
**Intent approved:** (pending)
**Repo / branch:** `tw-stock-demo`, `v0.0.21`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Risk:** medium (customer-facing host; database restore path)

## Goal

A bad change to the demo host can be undone in under 10 minutes, rehearsed: workloads by rolling back to the last good git
ref, data by restoring a nightly dump, and the cluster itself by a datastore copy taken before any bootstrap re-run.

## Context (from child A, as landed)

- `deploy/demo-host/deploy.sh` runs on kgi-vm from a tw-stock-demo checkout, as the deployer identity
  (`KUBECONFIG=~/.kube/config`, README step 3). It applies `deploy/demo-host/app` in two phases (all but backfill, then the
  backfill Job). Every image is digest-pinned, so a git ref fully defines the workloads.
- The deployer Role (namespace `stock-demo`) may create/update configmaps, services, PVCs, deployments, statefulsets, jobs and
  cronjobs; pods and pods/log read-only; **no secrets, no pods/exec**. This child does not change the Role.
- Postgres: StatefulSet `stock-demo-pg`, `postgres:17-alpine@sha256:f9cf3e1f…d07d73`, PVC `data` 2Gi, password in secret
  `stock-demo-pg` key `password`, database and user `stockdemo`.
- `bootstrap.sh install` (`install_host`) installs pinned k3s and writes the platform; run by the operator with sudo.

## Proofs

| # | Fact | Evidence |
|---|---|---|
| P1 | The pinned Postgres image has `pg_dump` and `pg_restore`, its `postgres` user is uid/gid 70, and `pg_dump` runs as 70 with a read-only root and `/tmp` tmpfs | Claude, m4 OrbStack, 2026-12-09T17:22Z: `id postgres` → `uid=70(postgres) gid=70(postgres)`; `pg_dump (PostgreSQL) 17.12`; `docker run --user 70:70 --read-only --tmpfs /tmp … pg_dump --version` → ok |
| P2 | k3s SQLite backup = copy `/var/lib/rancher/k3s/server/db/` and `/var/lib/rancher/k3s/server/token`; restore = put both back; `k3s etcd-snapshot` is documented only for embedded etcd | https://docs.k3s.io/datastore/backup-restore, read 2026-12-09: "To back up the SQLite datastore, take a copy of `/var/lib/rancher/k3s/server/db/`"; "you must also back up the server token file at `/var/lib/rancher/k3s/server/token`". The page does not say to stop k3s; this spec stops it for a consistent copy (SQLite WAL) |

## Change

### 1. Deploy record and rollback (`deploy/demo-host/deploy.sh`)

- `deploy.sh` (no argument, or `deploy`): refuse (exit 1, `FAIL: working tree is not clean`) when `git status --porcelain`
  is non-empty, so the recorded ref fully describes what was applied. Then the existing two phases, unchanged. Only after the
  backfill Job completes, update ConfigMap `demo-host-deploys` (namespace `stock-demo`, label
  `demo-host/record: "true"`): `previous` = old `current`, `current` = `git rev-parse HEAD` (40 hex), `history` = newest-first
  lines `<UTC ISO time> <sha> deploy|rollback`, at most 20 lines. A failed deploy changes nothing in the record.
- `deploy.sh rollback`: read `previous` from the ConfigMap; refuse (exit 1) if it is missing, not 40 hex, or not a commit in
  the local checkout (`git cat-file -e <sha>^{commit}`). Check it out into a temporary directory with
  `git worktree add --detach <tmp> <sha>` (removed by an EXIT trap with `git worktree remove --force`), render
  `<tmp>/deploy/demo-host/app` with the same kustomize command and apply only the non-backfill phase (data is not reloaded),
  wait for the same two rollouts, then swap `current`/`previous` and add a `rollback` history line. Print the elapsed seconds.
  A rollback that fails leaves the record unchanged.
- `deploy.sh status`: print `current`, `previous` and the history (read-only).
- The ConfigMap is not part of the kustomize overlay (so an apply never resets it) and carries no secret.

### 2. Nightly database backup (`deploy/demo-host/app/pg-backup.yaml`, listed in the app `kustomization.yaml`)

- PVC `stock-demo-pg-backups`, 2Gi, default storage class.
- CronJob `stock-demo-pg-backup`, schedule `0 20 * * *` (UTC, after the Taiwan close), `concurrencyPolicy: Forbid`,
  `successfulJobsHistoryLimit: 3`, `failedJobsHistoryLimit: 3`, label `demo-host/phase: platform-data` (applied in the
  non-backfill phase). Container: the same Postgres image digest; `runAsUser/runAsGroup/fsGroup: 70`, `runAsNonRoot`,
  `readOnlyRootFilesystem`, `allowPrivilegeEscalation: false`, all capabilities dropped, `/tmp` emptyDir; `PGPASSWORD` from
  secret `stock-demo-pg` key `password` via `secretKeyRef` (never in args). Command: `pg_dump -h stock-demo-pg -U stockdemo
  -d stockdemo -Fc -f /backups/stockdemo-<UTC yyyymmddTHHMMSSZ>.dump.partial`, then rename to `.dump` only on success; then
  keep the 7 newest `.dump` files and delete older ones and any `.partial`; then print the kept list (newest first) to the log.
- `deploy.sh backup-now`: `kubectl create job --from=cronjob/stock-demo-pg-backup stock-demo-pg-backup-manual-<ts>`, wait for
  completion (300 s), print its log.
- `deploy.sh backups`: print the kept list from the newest completed backup Job's log (read-only).

### 3. Restore (`deploy.sh restore <dump> [--to stockdemo_restore_check|--to stockdemo]`)

- `<dump>` must match `^stockdemo-[0-9]{8}T[0-9]{6}Z\.dump$` (no paths). Default target `stockdemo_restore_check`.
- A Job `stock-demo-pg-restore-<ts>` (same image and security context, mounts the backups PVC read-only):
  - `--to stockdemo_restore_check` (the drill): `dropdb --if-exists` + `createdb` that scratch database, then
    `pg_restore --no-owner -d stockdemo_restore_check /backups/<dump>`; then print the row count of every table in schema
    `public` of both databases. The live `stockdemo` database is never written.
  - `--to stockdemo` (real restore): refuses unless `DEMO_HOST_CONFIRM_RESTORE=stockdemo` is set in the environment; scales
    Grafana to 0 first, runs `pg_restore --clean --if-exists --no-owner -d stockdemo /backups/<dump>`, scales Grafana back to 1.
- `deploy.sh` waits for the Job (600 s), prints its log and elapsed seconds, and exits non-zero if it failed.

### 4. Datastore copy before a bootstrap re-run (`deploy/demo-host/bootstrap.sh`)

- At the start of `install_host`, after `preflight`: if `/var/lib/rancher/k3s/server/db` exists (k3s already installed),
  `systemctl stop k3s`, copy `server/db/` and `server/token` into `/var/lib/demo-host-backups/k3s-<UTC ts>/` (mode 0700,
  root), `systemctl start k3s`, keep the 3 newest such directories, then continue the install as today. A fresh host (no
  `db` directory) skips this. The copy is never printed (the token is a secret).
- README: a "Restore the k3s datastore" section with the manual steps (stop k3s, put `db/` and `token` back, start k3s),
  per P2; not scripted in this child.

### 5. README run order additions

`deploy.sh status | rollback | backup-now | backups | restore`, the rollback and restore drills (Acceptance E2–E3), and the
note that a real restore needs `DEMO_HOST_CONFIRM_RESTORE=stockdemo`.

## What NOT to do

- Do not change the deployer Role, the platform manifests, child A's security settings or the kgi-collector namespace.
- Do not put the database password in any argument, log line or ConfigMap; do not print the k3s token or copy it anywhere but
  the root-only backup directory.
- Do not run the backfill phase on rollback. Do not make the ConfigMap part of the kustomize overlay.
- Do not script the k3s datastore restore (manual, documented). No Slack, no pull agent (later child, proposal decision (b)).
- Do not touch the public delayed demo (`deploy/` outside `deploy/demo-host/` stays unchanged).

## Files

| File | Change |
|---|---|
| `deploy/demo-host/deploy.sh` | verbs `deploy` (default), `rollback`, `status`, `backup-now`, `backups`, `restore`; clean-tree check; record |
| `deploy/demo-host/app/pg-backup.yaml` | new: backups PVC + CronJob |
| `deploy/demo-host/app/kustomization.yaml` | add `pg-backup.yaml` to resources |
| `deploy/demo-host/bootstrap.sh` | datastore copy at the start of `install_host` |
| `deploy/demo-host/README.md` | verbs, drills, k3s restore steps |
| `tests/test_demo_host.py` | new tests below; `test_deploy_order` (`:377`) keeps passing unchanged |
| `CHANGELOG.md` | one entry |

## Contract readers

| Contract | Readers (git grep, tw-stock-demo origin/v0.0.21, 2026-12-09) | Change |
|---|---|---|
| `deploy.sh` invocation | `deploy/demo-host/README.md:7`; `tests/test_demo_host.py:385,391` (`test_deploy_order`), `:415` (shellcheck) | no-argument run keeps today's behaviour plus the clean-tree check and the record write |
| ConfigMap `demo-host-deploys` | new; read and written only by `deploy.sh` | new |
| CronJob/PVC `stock-demo-pg-backup*` | new; read by `deploy.sh backups/restore` | new |
| `/var/lib/demo-host-backups/` | new; written by `bootstrap.sh`, read by the README procedure | new |

## New tests (`tests/test_demo_host.py`)

Recording stubs for `kubectl` and `git` (the existing pattern in this file); behavioural, no text greps of the scripts.

1. `test_deploy_refuses_dirty_tree` — stub `git status --porcelain` non-empty → exit 1, no kubectl apply. Control: clean → applies.
2. `test_deploy_records_after_backfill_only` — success → ConfigMap written with `current`=HEAD, `previous`=old current,
   history line added; backfill wait fails → no ConfigMap write. Mutant: write before the backfill wait.
3. `test_history_capped_at_20` — 25 prior lines → 20 kept, newest first.
4. `test_rollback_uses_recorded_previous` — rollback applies the render of a worktree at `previous` (not HEAD), skips the
   backfill phase, swaps the record. Mutants: use HEAD; run backfill.
5. `test_rollback_refuses_bad_previous` — missing, non-hex, unknown commit → exit 1, nothing applied, record unchanged.
6. `test_rollback_failure_keeps_record` — rollout wait fails → record unchanged; the temporary worktree is removed.
7. `test_backup_cronjob_locked_down` — rendered CronJob: image digest equals the Postgres StatefulSet's, uid/gid/fsGroup 70,
   non-root, read-only root, no privilege escalation, capabilities dropped, `PGPASSWORD` via `secretKeyRef`, no password or
   `secret` name in `args`/`command`, `concurrencyPolicy: Forbid`, schedule `0 20 * * *`. Mutant: password in args.
8. `test_backup_script_keeps_seven_and_renames_on_success` — run the CronJob's shell script against a temp dir with a stub
   `pg_dump`: 9 existing dumps + 1 new → 7 newest kept, `.partial` removed; stub `pg_dump` failing → no new `.dump`, existing
   7 untouched. Mutant: keep 8 / delete newest.
9. `test_restore_drill_never_targets_live_db` — default target is `stockdemo_restore_check`; the rendered Job's commands never
   write `-d stockdemo` (only read counts). Mutant: default to `stockdemo`.
10. `test_real_restore_needs_confirmation` — `--to stockdemo` without `DEMO_HOST_CONFIRM_RESTORE=stockdemo` → exit 1, no Job;
    with it → Job created, Grafana scaled 0 then 1.
11. `test_restore_rejects_bad_dump_names` — `../x`, `/backups/a.dump`, `stockdemo-1.dump` → exit 1.
12. `test_bootstrap_copies_datastore_only_when_installed` — fake root with `server/db` + `token`: stop, copy (mode 0700),
    start, keep 3 newest; fresh fake root → no stop/copy. The token value never appears in stdout/stderr. Mutant: copy
    without stopping k3s.
13. `test_record_configmap_not_in_overlay` — `kubectl kustomize deploy/demo-host/app` contains no `demo-host-deploys`.

## Acceptance

```yaml
must:
  - id: M1
    text: deploy.sh records each successful deploy's git ref; deploy.sh rollback redeploys the recorded previous ref (workloads only) and updates the record
  - id: M2
    text: a nightly CronJob keeps the 7 newest database dumps; deploy.sh restore rehearses into a scratch database by default and restores the live database only with an explicit confirmation
  - id: M3
    text: bootstrap.sh install copies the k3s datastore and token to a root-only directory before changing an existing install
must_not:
  - id: N1
    text: rollback deploys anything but the recorded previous ref, or reruns the backfill
    red_on_prefix: test 4 (no rollback verb before this child)
  - id: N2
    text: the record changes after a failed deploy or rollback, or records a dirty tree
    red_on_prefix: tests 1, 2, 6
  - id: N3
    text: the backup keeps the wrong set of dumps, or a failed dump replaces a good one
    red_on_prefix: test 8
  - id: N4
    text: a restore drill writes the live database, or a real restore runs without confirmation
    red_on_prefix: tests 9, 10
  - id: N5
    text: the database password or k3s token appears in an argument, log line or ConfigMap, or the backup runs as root
    red_on_prefix: tests 7, 12
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3, N4, N5]
    command: by Claude - env -i HOME PATH(BSD+Homebrew) TMPDIR REQUIRE_SHELLCHECK=1 python3 -m pytest -q tests; shellcheck -S warning deploy/demo-host/*.sh; each named mutant applied (proven) and its test red; tests red on the child-A commit 99795c9
    intent: "Before anything touches the demo host, tests show that rollback returns to exactly the last good version without reloading data, a failed deploy never overwrites the record, backups keep the right seven copies, a restore rehearsal never touches the real database, and no password or token is ever printed."
  - id: E2
    kind: live
    by: claude (over SSH on kgi-vm as the deployer, after child A is installed)
    proves: [M1]
    check: deploy ref X; deploy ref Y (a commit that changes only the TAIEX dashboard title); time deploy.sh rollback; Grafana shows X's title; deploy.sh status shows the swap; elapsed under 600 s
    intent: "On the real demo host, Claude deploys a small visible change, then rolls it back, and shows you the old dashboard title is back and how many seconds it took."
  - id: E3
    kind: live
    by: claude (over SSH on kgi-vm as the deployer)
    proves: [M2]
    check: deploy.sh backup-now; deploy.sh restore <newest> (drill target); the per-table row counts of stockdemo_restore_check equal stockdemo's; elapsed under 600 s; the live database is untouched
    intent: "Claude takes a backup now and restores it into a separate practice database, then shows you the two have the same row counts, without touching the live data."
  - id: E4
    kind: live
    by: operator (sudo on kgi-vm)
    proves: [M3]
    check: sudo bash deploy/demo-host/bootstrap.sh install on the already-installed host, then sudo ls -l /var/lib/demo-host-backups/ shows one k3s-<ts> directory (mode drwx------) and bootstrap.sh check still passes
    intent: "When you rerun the install on the demo host, it first saves a copy of the cluster's own data in a root-only folder, and the host still passes its checks afterwards."
interface:
  - bash deploy/demo-host/deploy.sh [deploy|rollback|status|backup-now|backups|restore <dump> [--to stockdemo_restore_check|--to stockdemo]]
  - env DEMO_HOST_CONFIRM_RESTORE=stockdemo (real restore only)
```
