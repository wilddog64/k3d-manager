# tw-stock-demo v0.0.21 child B — demo host undo: deploy record, rollback, nightly database backup, datastore copy

**Status:** DRAFT — rev 2, 2026-12-09 (Claude); Neon round 1 NEEDS REWORK applied (8 blocking, 7 should-fix, 3 nits); Neon round 2 next, then intents
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`; builds on child A
`docs/plans/tw-stock-demo-v0.0.21-child-a-demo-host-infra.md` (landed tw-stock-demo@99795c9)
**Proposal:** `docs/plans/proposal-cheap-undo-and-risk-tiered-auto-land.md` item A1 (accepted 2026-12-09)
**Approval:** operator 2026-12-09: proposal "Yes" (A1 next, before the friend's first demo); "You can go ahead to write undo spec"
**Intent approved:** (pending)
**Repo / branch:** `tw-stock-demo`, `v0.0.21`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Risk:** medium (customer-facing host; database restore path)

## Goal

A bad change to the demo host can be undone in under 10 minutes, rehearsed: workloads by rolling back to a recorded good
git ref, data by restoring a nightly dump, and the cluster itself from a datastore copy taken before any bootstrap re-run.

## Scope and limits (stated, accepted)

- **Rollback is workloads-only.** It re-applies an older ref's manifests; it does not prune objects a newer ref added, and
  it does not undo schema or data changes (schema changes must be expand-only; `sql/load.sql` uses positional
  `INSERT … SELECT *`). Destructive data or schema mistakes are undone with `deploy.sh restore --to stockdemo`.
- **Backups live on the same disk and VM** as the database. They cover bad deploys, bad writes and corruption, not loss
  of the VM. Off-host copies are a later child, required before non-re-fetchable KGI intraday data is collected. Sizing:
  7 compressed dumps plus one in progress must fit the 2Gi PVC; the backup log prints each dump's size.

## Context (from child A, as landed)

- `deploy/demo-host/deploy.sh` runs on kgi-vm from a tw-stock-demo checkout, as the deployer identity
  (`KUBECONFIG=~/.kube/config`, README step 3), applying `deploy/demo-host/app` in two phases (all but backfill, then the
  backfill Job). Images are digest-pinned, so a git ref fully defines the workloads.
- The deployer Role (namespace `stock-demo`): create/update/patch/delete on configmaps, services, PVCs, deployments,
  statefulsets, jobs, cronjobs; pods and pods/log read-only; **no secrets, no pods/exec, no `deployments/scale`**. This
  child does not change the Role (so: `kubectl patch` replicas, never `kubectl scale`).
- `tw-stock-taiex-dashboard` uses `disableNameSuffixHash: true`, so a dashboard-only change does not restart Grafana.
- Postgres: StatefulSet `stock-demo-pg`, `postgres:17-alpine@sha256:f9cf3e1f…d07d73`, PVC `data` 2Gi, password in secret
  `stock-demo-pg` key `password`, database and user `stockdemo`; the Grafana role `grafana_ro` has `SELECT` grants.
- k3s runs with `secrets-encryption: true`: secrets in the datastore are encrypted with a key kept under
  `/var/lib/rancher/k3s/server/cred/`, so a datastore copy without that directory cannot be restored.

## Proofs

| # | Fact | Evidence |
|---|---|---|
| P1 | The pinned Postgres image has `pg_dump` and `pg_restore`, its `postgres` user is uid/gid 70, and `pg_dump` runs as 70 with a read-only root and `/tmp` tmpfs | Claude, m4 OrbStack, 2026-12-09T17:22Z: `id postgres` → `uid=70(postgres) gid=70(postgres)`; `pg_dump (PostgreSQL) 17.12`; `docker run --user 70:70 --read-only --tmpfs /tmp … pg_dump --version` → ok |
| P2 | k3s SQLite backup = copy `server/db/` and `server/token`; restore = put both back | https://docs.k3s.io/datastore/backup-restore, read 2026-12-09: "To back up the SQLite datastore, take a copy of `/var/lib/rancher/k3s/server/db/`"; "you must also back up the server token file at `/var/lib/rancher/k3s/server/token`". The page does not say to stop k3s; this spec stops it (SQLite WAL consistency). Because of `secrets-encryption`, this spec also copies `server/cred/` and `server/tls/` whole (no file names assumed). **Owed at E4:** the operator's `sudo ls` of the copy shows `db/`, `token`, `cred/`, `tls/` |

## Change

### 1. Deploy record and rollback (`deploy/demo-host/deploy.sh`)

- `ROOT_DIR` comes from `git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel`; all paths derive from it.
  `set +x` stays. Unknown verbs → exit 2 with usage.
- Record = ConfigMap `demo-host-deploys` (namespace `stock-demo`, label `demo-host/record: "true"`, not in the overlay,
  no secret) with keys `current`, `previous`, `attempt`, `history`. Reading it: `NotFound` means "no record yet"; any other
  `kubectl` error aborts (exit 1) without writing.
- `deploy.sh` / `deploy.sh deploy`: refuse (exit 1, `FAIL: working tree is not clean`) if `git status --porcelain` is
  non-empty. Set `attempt` = HEAD. Run today's two phases, then `kubectl rollout restart deployment/grafana` and wait for
  its rollout (so provisioned dashboards reload). On success: if HEAD ≠ `current`, `previous` = old `current`; `current` =
  HEAD; clear `attempt`; add a history line `<UTC ISO> <sha> deploy` (newest first, max 20). If HEAD = `current`, only the
  history line is added (`previous` kept). On failure `attempt` stays set and `current`/`previous` are unchanged.
- `deploy.sh rollback`: the target is `current` if `attempt` is set and differs from `current` (undoing a failed deploy),
  otherwise `previous`; print which and why. Refuse (exit 1, nothing applied, record unchanged) if the target is empty, not
  40 hex, or not a local commit (`git cat-file -e -- "<sha>^{commit}"`). Steps: delete any `stock-demo-backfill` Job
  (`--ignore-not-found --wait=true`); `git worktree add --detach -- "$tmp" "$sha"`; render `$tmp/deploy/demo-host/app` with
  the same kustomize command; apply only the non-backfill phase; wait for the two rollouts; `rollout restart` Grafana and
  wait. On success: if the target was `previous`, swap `current`/`previous`; if it was `current`, keep both; clear
  `attempt`; add `<UTC ISO> <sha> rollback`. On failure the record is unchanged. The EXIT trap runs
  `git worktree remove --force -- "$tmp" || true; rm -rf -- "$tmp"`. Print elapsed seconds.
- `deploy.sh status`: print `current`, `previous`, `attempt` and the history (read-only).

### 2. Nightly database backup (`deploy/demo-host/app/pg-backup.yaml`, listed in the app `kustomization.yaml`)

- PVC `stock-demo-pg-backups`, 2Gi, default storage class.
- CronJob `stock-demo-pg-backup`: schedule `0 20 * * *`, `timeZone: Etc/UTC`, `concurrencyPolicy: Forbid`,
  `successfulJobsHistoryLimit: 3`, `failedJobsHistoryLimit: 3`, job template label `app: stock-demo-pg-backup`,
  `backoffLimit: 0`, `activeDeadlineSeconds: 1800`, `ttlSecondsAfterFinished: 604800`. Pod: `automountServiceAccountToken:
  false`, `seccompProfile: RuntimeDefault`, `runAsUser/runAsGroup/fsGroup: 70`, `runAsNonRoot`, `readOnlyRootFilesystem`,
  `allowPrivilegeEscalation: false`, capabilities dropped, `/tmp` emptyDir, resource requests and limits; image = the
  Postgres StatefulSet's digest; `PGPASSWORD` from secret `stock-demo-pg` key `password` via `secretKeyRef` (never in
  args).
- Script (`set -eu`, `LC_ALL=C`): take an exclusive `flock -n /backups/.backup.lock` (exit 1 if held); dump to
  `/backups/stockdemo-<UTC yyyymmddTHHMMSSZ>.dump.partial-$HOSTNAME`; an EXIT trap removes only this run's `.partial-*`;
  on success rename to `.dump`; keep the 7 newest `.dump` by file name (lexicographic = chronological); delete
  `.partial-*` files older than 1 day; print the kept list with sizes, newest first.
- `deploy.sh backup-now`: refuse if a Job with `app=stock-demo-pg-backup` is active; create Job
  `stock-demo-pg-backup-manual-<yyyymmddhhmmss>` (lowercase digits only) from the CronJob; wait for `Complete` or
  `Failed` (whichever first, 600 s); print its log; exit non-zero on failure; delete manual backup Jobs beyond the newest 3.
- `deploy.sh backups`: print the kept list from the newest **succeeded** Job with `app=stock-demo-pg-backup` (scheduled or
  manual), by completion time.

### 3. Restore (`deploy.sh restore <dump> [--to stockdemo_restore_check|--to stockdemo]`)

- `<dump>` must match `^stockdemo-[0-9]{8}T[0-9]{6}Z\.dump$`; `--to` must be exactly one of the two names (else exit 2).
  Default `stockdemo_restore_check`.
- A Job `stock-demo-pg-restore-<yyyymmddhhmmss>` with the same pod hardening as §2, the backups PVC mounted read-only,
  `backoffLimit: 0`, `activeDeadlineSeconds: 1200`, `ttlSecondsAfterFinished: 86400`, label `app: stock-demo-pg-restore`.
  `deploy.sh` waits for `Complete` or `Failed` (900 s), prints the log and elapsed seconds, and exits non-zero on failure.
- **Drill (`--to stockdemo_restore_check`):** `dropdb --if-exists` and `createdb` the scratch database, `pg_restore
  --no-owner --no-privileges -d stockdemo_restore_check`, then print exact `SELECT count(*)` for every table in
  `pg_tables WHERE schemaname = 'public'` of both databases and `MATCH`/`MISMATCH` per table, then `dropdb` the scratch
  database (also in the script's EXIT trap). The live database is only read.
- **Real restore (`--to stockdemo`):** refuses unless `DEMO_HOST_CONFIRM_RESTORE=stockdemo`. Refuses if a Job of
  `stock-demo-daily`, `stock-demo-backfill` or `stock-demo-pg-backup` is active. Then, with an EXIT trap in `deploy.sh` that
  always restores what it changed: patch CronJobs `stock-demo-daily` and `stock-demo-pg-backup` to `suspend: true`; patch
  Grafana `replicas: 0` (`kubectl patch deployment grafana --type=merge`) and wait for its pods to be deleted; run the Job
  with `pg_restore --single-transaction --exit-on-error --clean --if-exists --no-owner -d stockdemo` (privileges kept so
  `grafana_ro` keeps `SELECT`); the trap patches Grafana back to `replicas: 1` and un-suspends both CronJobs, on success and
  on failure.

### 4. Datastore copy before a bootstrap re-run (`deploy/demo-host/bootstrap.sh`)

- New overridable paths beside the existing ones: `K3S_DATA_DIR` (default `/var/lib/rancher/k3s`) and `BACKUP_DIR`
  (default `/var/lib/demo-host-backups`); tests point both into `tmp_path`.
- In `install_k3s`, **after** the pinned-version compatibility check and before anything that changes k3s: if
  `$K3S_DATA_DIR/server/db` exists, require `server/token` too (else fail before stopping anything); `umask 077`; create
  `$BACKUP_DIR` mode 0700; `systemctl stop k3s`; copy `server/db/`, `server/token`, `server/cred/`, `server/tls/` into
  `$BACKUP_DIR/k3s-<UTC ts>.partial`; rename to `k3s-<UTC ts>`; `systemctl start k3s`; keep the 3 newest. A trap active
  during the copy removes the `.partial` directory and runs `systemctl start k3s` if anything fails, then exits non-zero.
  Fresh host (no `server/db`): skip. Nothing from the copy is printed.
- README: "Restore the k3s datastore" (stop k3s, put `db/`, `token`, `cred/`, `tls/` back, start k3s); uninstall adds
  `rm -rf /var/lib/demo-host-backups`.

### 5. README

Verbs (`deploy`, `rollback`, `status`, `backup-now`, `backups`, `restore`), the scope and limits above, the drills
(Acceptance E2–E3), and `DEMO_HOST_CONFIRM_RESTORE=stockdemo` for a real restore.

## What NOT to do

- Do not change the deployer Role, the platform manifests, child A's security settings or the kgi-collector namespace.
- Do not use `kubectl scale`. Do not put the database password in any argument, log line or ConfigMap; do not print or copy
  the k3s token, `cred/` or `tls/` anywhere but the root-only backup directory.
- Do not run the backfill phase on rollback; do not make the record ConfigMap part of the overlay; do not use `--prune`.
- Do not script the k3s datastore restore; no Slack, no pull agent (later child, proposal decision (b)).
- Do not touch the public delayed demo (`deploy/` outside `deploy/demo-host/`).

## Files

| File | Change |
|---|---|
| `deploy/demo-host/deploy.sh` | verbs, `ROOT_DIR`, clean-tree check, record, Grafana restart, rollback, backup and restore verbs |
| `deploy/demo-host/app/pg-backup.yaml` | new: backups PVC + CronJob |
| `deploy/demo-host/app/kustomization.yaml` | add `pg-backup.yaml` |
| `deploy/demo-host/bootstrap.sh` | `K3S_DATA_DIR`, `BACKUP_DIR`; datastore copy in `install_k3s` |
| `deploy/demo-host/README.md` | verbs, limits, drills, k3s restore, uninstall line |
| `tests/test_demo_host.py` | new tests below; existing `test_overlay_matches_root_inputs` (`:64`) adds `pg-backup.yaml` to its demo-host-only set; `test_deploy_order` (`:377`) stubs `git` (clean tree) and expects the Grafana restart; `test_demo_host_files_have_no_host_identifiers` (`:396`) allows the `.dump`/`.partial` extensions; `test_only_grafana_nodeport_and_no_host_exposure` and `test_bootstrap_kubeconfig_write` (`:306`) keep passing (the latter with `K3S_DATA_DIR`/`BACKUP_DIR` in `tmp_path`) |
| `CHANGELOG.md` | one entry |

## Contract readers

| Contract | Readers (git grep, tw-stock-demo origin/v0.0.21, 2026-12-09) | Change |
|---|---|---|
| `deploy.sh` invocation | `deploy/demo-host/README.md:7`; `tests/test_demo_host.py:385,391` (`test_deploy_order`), `:415` (shellcheck) | no-argument run = `deploy` verb: clean-tree check, Grafana restart, record |
| app overlay resources | `tests/test_demo_host.py:64` (`test_overlay_matches_root_inputs`), the NodePort/exposure test | gains `pg-backup.yaml` |
| demo-host file contents | `tests/test_demo_host.py:396` (host-identifier scan) | new `.dump`/`.partial` names |
| `install_host` / `install_k3s` | `tests/test_demo_host.py:306` (`test_bootstrap_kubeconfig_write`) | new datastore-copy step behind `K3S_DATA_DIR`/`BACKUP_DIR` |
| ConfigMap `demo-host-deploys`; CronJob/PVC/Jobs `stock-demo-pg-*`; `/var/lib/demo-host-backups/` | new; only `deploy.sh`, `bootstrap.sh` and the README | new |

## New tests (`tests/test_demo_host.py`)

Recording stubs for `kubectl`, `git` and `systemctl` (the file's existing pattern); behavioural; each must_not test names
its mutant.

1. `test_deploy_refuses_dirty_tree` — dirty → exit 1, no apply, no record write; clean → applies (control). Mutant: skip the check.
2. `test_deploy_record_success_and_failure` — success sets `previous`=old current, `current`=HEAD, clears `attempt`,
   restarts Grafana; backfill failure leaves `current`/`previous` unchanged and `attempt`=HEAD. Mutant: write before the backfill wait.
3. `test_redeploy_same_sha_keeps_previous` — HEAD = current → `previous` unchanged, history line added. Mutant: always shift.
4. `test_history_capped_at_20` — 25 prior lines → 20 kept, newest first.
5. `test_record_read_error_aborts` — `kubectl get` exits 1 with a non-NotFound error → exit 1, no write; NotFound → treated
   as empty (control). Mutant: treat every error as empty.
6. `test_rollback_uses_previous_and_skips_backfill` — renders a worktree at `previous`, deletes a leftover backfill Job,
   never applies the backfill phase, restarts Grafana, swaps the record. Mutants: use HEAD; run backfill.
7. `test_rollback_after_failed_deploy_targets_current` — `attempt` set ≠ current → target `current`, record kept, `attempt`
   cleared. Mutant: always use `previous`.
8. `test_rollback_refusals_and_failure` — empty/non-hex/unknown target → exit 1, nothing applied; a rollout failure keeps
   the record; the worktree is removed in every case, including when `git worktree add` fails.
9. `test_unknown_verb_and_status` — unknown verb → exit 2; `status` prints the three keys and makes no write.
10. `test_backup_cronjob_locked_down` — rendered CronJob: digest equals the StatefulSet's; uid/gid/fsGroup 70; non-root;
    read-only root; seccomp RuntimeDefault; no SA token; capabilities dropped; resources set; `backoffLimit: 0`;
    `timeZone: Etc/UTC`; schedule; Forbid; job label; `PGPASSWORD` via `secretKeyRef`, no secret value or name in
    command/args. Mutants: password in args; `runAsUser: 0`.
11. `test_backup_script_retention_partial_and_lock` — run the CronJob script against a temp dir with stub `pg_dump`/`flock`:
    9 dumps + 1 new → 7 newest by name kept; a failing `pg_dump` leaves no new `.dump`, removes only its own `.partial-*`,
    and keeps another run's fresh `.partial-*`; a held lock → exit 1 with no dump. Mutants: keep 8; delete newest; write
    straight to `.dump`; remove every `.partial`.
12. `test_backup_now_and_backups` — refuses while a backup Job is active; the created Job name matches
    `^stock-demo-pg-backup-manual-[0-9]{14}$`; waits on Complete or Failed and exits non-zero on Failed with the log
    printed; prunes manual Jobs beyond 3; `backups` reads the newest succeeded Job.
13. `test_restore_validation` — bad dump names (`../x`, `/backups/a.dump`, `stockdemo-1.dump`) and `--to postgres` /
    `--to 'x;y'` → exit 2, no Job.
14. `test_restore_drill_never_writes_live_db` — default target is the scratch database; the rendered Job script writes only
    `stockdemo_restore_check`, uses exact `count(*)`, `--no-privileges`, and drops the scratch database in its trap; the
    restore Job carries the §2 pod hardening and `secretKeyRef`. Mutant: default to `stockdemo`.
15. `test_real_restore_guarded_and_recovers` — without confirmation → exit 1; an active daily Job → exit 1; confirmed:
    CronJobs suspended and Grafana patched to 0 (never `scale`) and waited, `pg_restore --single-transaction
    --exit-on-error`; when the Job fails, Grafana is patched back to 1 and both CronJobs resumed. Mutant: no trap.
16. `test_bootstrap_datastore_copy` — fake `K3S_DATA_DIR` with `db/`, `token`, `cred/`, `tls/`: stop → copy (dirs 0700,
    token 0600) → start, keep 3; fresh root → no stop; missing `token` → fail before stop; a copy failure → `.partial`
    removed and k3s started; the token value never appears in output. Mutants: copy without stopping; no recovery trap;
    skip `cred/`.
17. `test_record_configmap_not_in_overlay` — the rendered overlay has no `demo-host-deploys`.

## Acceptance

```yaml
must:
  - id: M1
    text: deploy.sh records each successful deploy's git ref (a same-ref redeploy keeps the previous one); deploy.sh rollback returns workloads to the recorded previous ref, or to current after a failed deploy, reloads Grafana dashboards, and updates the record
  - id: M2
    text: a nightly CronJob keeps the 7 newest database dumps; deploy.sh restore rehearses into a scratch database by default, and restores the live database only with an explicit confirmation, atomically, putting Grafana and the CronJobs back even on failure
  - id: M3
    text: bootstrap.sh install copies the k3s datastore, token, cred and tls to a root-only directory before changing an existing install, and restarts k3s if the copy fails
must_not:
  - id: N1
    text: rollback deploys anything but its stated target, or reruns the backfill
    red_on_prefix: tests 6, 7 (no rollback verb on 99795c9)
  - id: N2
    text: the record changes after a failed deploy or rollback, records a dirty tree, loses previous on a same-ref redeploy, or is overwritten after a read error
    red_on_prefix: tests 1, 2, 3, 5, 8
  - id: N3
    text: the backup keeps the wrong set of dumps, a failed dump replaces a good one, or one run deletes another run's dump in progress
    red_on_prefix: test 11
  - id: N4
    text: a restore drill writes the live database, a real restore runs without confirmation or during an active job, or leaves Grafana down or CronJobs suspended
    red_on_prefix: tests 14, 15
  - id: N5
    text: the database password or k3s token appears in an argument, log line or ConfigMap, a backup or restore pod runs as root, or a failed datastore copy leaves k3s stopped
    red_on_prefix: tests 10, 14, 16
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3, N4, N5]
    command: by Claude - env -i HOME PATH(BSD+Homebrew) TMPDIR REQUIRE_SHELLCHECK=1 make test-all (pytest, shellcheck, lint); each named mutant applied (proven) and its test red; the new tests red on 99795c9
    intent: "Before anything touches the demo host, tests show that rollback returns to exactly the right version without reloading data, a failed or repeated deploy never spoils the record, backups keep the right seven copies even when two run at once, a restore rehearsal never touches the real database, a real restore always brings the dashboard back, and no password or token is ever printed."
  - id: E2
    kind: live
    by: claude (over SSH on kgi-vm as the deployer) and operator (Grafana view)
    proves: [M1]
    check: on a temporary local branch on kgi-vm (never pushed, deleted after), deploy ref X, then ref Y (Y changes only the TAIEX dashboard title); time deploy.sh rollback; Claude shows ConfigMap tw-stock-taiex-dashboard has X's title, deploy.sh status shows the swap, elapsed under 600 s; the operator confirms X's title in Grafana
    intent: "On the real demo host, Claude deploys a small visible change, then rolls it back and shows how many seconds it took; you open Grafana and see the old dashboard title is back."
  - id: E3
    kind: live
    by: claude (over SSH on kgi-vm as the deployer)
    proves: [M2]
    check: deploy.sh backup-now; deploy.sh restore <newest> (drill); every table MATCH on exact counts; the scratch database is gone afterwards; elapsed under 600 s
    intent: "Claude takes a backup now and restores it into a separate practice database, shows you every table has the same row count as the live one, and the practice copy is removed afterwards; the live data is never touched."
  - id: E4
    kind: live
    by: operator (sudo on kgi-vm)
    proves: [M3]
    check: sudo bash deploy/demo-host/bootstrap.sh install on the installed host; sudo ls -la /var/lib/demo-host-backups/ /var/lib/demo-host-backups/k3s-*/ shows drwx------ on both, db/, cred/, tls/ and token as -rw-------; bootstrap.sh check still passes
    intent: "When you rerun the install on the demo host, it first saves a copy of the cluster's own data and keys in a root-only folder, and the host still passes its checks afterwards."
interface:
  - bash deploy/demo-host/deploy.sh [deploy|rollback|status|backup-now|backups|restore <dump> [--to stockdemo_restore_check|--to stockdemo]]
  - env DEMO_HOST_CONFIRM_RESTORE=stockdemo (real restore only); bootstrap.sh env K3S_DATA_DIR, BACKUP_DIR (tests)
```
